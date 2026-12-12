import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/concept_map.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/post_writer.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:intbook/engine/regenerator.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_provider.dart';
import 'post_writer_test.dart' show answer, book, item, leaderQuote;

final prompts = Prompts.fromStrings({'write_posts': 'SYS'}, {'write_posts': {}});

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late ConceptMap map;
  late List<Post> first;

  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await repo.saveBook(book(), filePath: 'x');
    await repo.saveChapterConcepts('k', 0, const [RawConcept(name: 'Leader', summary: 's', prerequisites: [], units: [1, 2])]);
    map = await repo.loadMap();
    final fake = FakeProvider({'write_posts': [answer([item('k:leader', 1, leaderQuote, reel: true)])]});
    first = (await PostWriter(provider: fake, prompts: prompts, repo: repo, now: () => DateTime.utc(2026, 12, 12, 8))
            .write([WriteJob(concept: map.concepts['k:leader']!, reel: true)]))
        .posts;
  });
  tearDown(() => repo.db.close());

  Post of(PostKind k) => first.firstWhere((p) => p.kind == k);
  Regenerator regen(FakeProvider p) => Regenerator(provider: p, prompts: prompts, repo: repo, now: () => DateTime.utc(2026, 12, 12, 9));
  Future<String?> status(String id) async => (await repo.postStatuses([id]))[id];

  test('asks again with the reader note, the old text and the strict rule', () async {
    final fake = FakeProvider({'write_posts': [answer([item('k:leader', 1, leaderQuote)])]});
    await regen(fake).regenerate(of(PostKind.text).id, 'Leaders do not batch writes');
    final user = fake.requests.single.user;
    expect(user, contains('FLAGGED'));
    expect(user, contains('Leaders do not batch writes'));
    expect(user, contains('Body for k:leader')); // the old post's text
    expect(user, contains('IMPORTANT'));
    expect(user, contains('reel: no'));
  });

  test('a fixed post replaces the old one in its place; the old one is kept as flagged', () async {
    final old = of(PostKind.text);
    final fake = FakeProvider({'write_posts': [answer([item('k:leader', 1, leaderQuote)])]});
    final r = await regen(fake).regenerate(old.id, 'wrong');
    expect(r.fixed, isTrue);
    expect(r.message, 'Rewritten from the book.');
    expect(r.post!.kind, PostKind.text);
    expect(r.post!.createdAt, old.createdAt);
    expect(await status(old.id), 'flagged');
    expect(await status(r.post!.id), 'ready');
    // Only the flagged post was replaced: no second quiz or reel.
    expect(await repo.countReady(const [PostKind.reel]), 1);
    expect((await repo.readyPosts(kinds: const [PostKind.text])).map((p) => p.id), [r.post!.id]);
  });

  test('a rewrite that fails the quote check twice keeps the old post', () async {
    final old = of(PostKind.text);
    final bad = answer([item('k:leader', 1, 'words that are not in the book at all here')]);
    final r = await regen(FakeProvider({'write_posts': [bad, bad]})).regenerate(old.id, 'wrong');
    expect(r.fixed, isFalse);
    expect(r.message, "Couldn't fix this post. Your note is saved.");
    expect(await status(old.id), 'ready');
  });

  test('a flagged reel is rewritten as a reel', () async {
    final old = of(PostKind.reel);
    final fake = FakeProvider({'write_posts': [answer([item('k:leader', 1, leaderQuote, reel: true)])]});
    final r = await regen(fake).regenerate(old.id, 'wrong');
    expect(fake.requests.single.user, contains('reel: yes'));
    expect(r.post!.kind, PostKind.reel);
    expect(await status(old.id), 'flagged');
  });

  test('a flagged quick check is rewritten and held like the first one', () async {
    final old = of(PostKind.quiz);
    final r = await regen(FakeProvider({'write_posts': [answer([item('k:leader', 1, leaderQuote)])]})).regenerate(old.id, 'wrong');
    expect(r.post!.kind, PostKind.quiz);
    expect(await status(r.post!.id), 'held');
    expect(await status(old.id), 'flagged');
  });

  test('a provider error keeps the old post and says the note is saved', () async {
    final old = of(PostKind.text);
    final r = await regen(FakeProvider({})).regenerate(old.id, 'wrong');
    expect(r.fixed, isFalse);
    expect(r.message, contains('Your note is saved.'));
    expect(await status(old.id), 'ready');
  });
}
