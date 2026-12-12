import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/post_writer.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:intbook/engine/regenerator.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../engine/post_writer_test.dart' show answer, book, followerQuote, item, leaderQuote;
import '../support/fake_provider.dart';
import 'app_state_test.dart' show models;

final prompts = Prompts.fromStrings({'write_posts': 'SYS'}, {'write_posts': {}});

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;

  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await repo.saveBook(book(), filePath: 'x');
    await repo.saveChapterConcepts('k', 0, const [
      RawConcept(name: 'Leader', summary: 's', prerequisites: [], units: [1, 2]),
      RawConcept(name: 'Follower', summary: 's', prerequisites: [], units: [3]),
    ]);
    await repo.setBookStatus('k', 'ready');
    final map = await repo.loadMap();
    final fake = FakeProvider({'write_posts': [answer([item('k:leader', 1, leaderQuote), item('k:follower', 3, followerQuote)])]});
    await PostWriter(provider: fake, prompts: prompts, repo: repo, now: () => DateTime.utc(2026, 12, 12, 8))
        .write([WriteJob(concept: map.concepts['k:leader']!), WriteJob(concept: map.concepts['k:follower']!)]);
  });
  tearDown(() => repo.db.close());

  Future<AppState> state(FakeProvider? provider) async {
    final s = AppState(AppServices(repo: repo, prompts: prompts, models: models, keys: MemoryKeyStore(), providerOverride: provider));
    await s.refresh();
    return s;
  }

  test('with an AI service, a flagged post is rewritten and takes the old one\'s place', () async {
    final s = await state(FakeProvider({'write_posts': [answer([item('k:leader', 1, leaderQuote)])]}));
    final old = s.feed.first.post.id;
    expect(s.feed.map((f) => f.post.conceptId), ['k:leader', 'k:follower']);
    final message = await s.flag(old, 'This mixes up leaders and followers');
    expect(message, fixedMessage);
    expect(s.feed.map((f) => f.post.conceptId), ['k:leader', 'k:follower']);
    expect(s.feed.first.post.id, isNot(old));
    expect(await repo.flags(old), ['This mixes up leaders and followers']);
  });

  test('I-3: flagging a post again while it is being rewritten does not start a second rewrite', () async {
    final fake = FakeProvider({'write_posts': [answer([item('k:leader', 1, leaderQuote)])]});
    final s = await state(fake);
    final old = s.feed.first.post.id;
    final results = await Future.wait([s.flag(old, 'one'), s.flag(old, 'two')]);
    expect(results, [fixedMessage, 'Already rewriting this post. Your note is saved.']);
    expect(fake.requests, hasLength(1));
    expect(s.feed.where((f) => f.post.conceptId == 'k:leader'), hasLength(1));
    expect(await repo.flags(old), ['one', 'two']);
  });

  test('I-3: replacing an already replaced post is a no-op', () async {
    final s = await state(null);
    final old = s.feed.first.post;
    Post copy(String id) => Post.fromJson({...old.toJson(), 'id': id});
    await repo.replacePost(old.id, copy('new-1'));
    await repo.replacePost(old.id, copy('new-2'));
    expect((await repo.postStatuses(['new-1', 'new-2'])).keys, ['new-1']);
  });

  test('I-4: a saved post stays saved after it is rewritten', () async {
    final s = await state(FakeProvider({'write_posts': [answer([item('k:leader', 1, leaderQuote)])]}));
    final old = s.feed.first.post.id;
    await s.toggleSave(old);
    await s.flag(old, 'wrong');
    expect(s.feed.first.saved, isTrue);
    expect(await repo.savedPostIds(), {s.feed.first.post.id});
  });

  test('without an AI service the note is saved and the post stays', () async {
    final s = await state(null);
    final old = s.feed.first.post.id;
    final message = await s.flag(old, 'wrong');
    expect(message, noteSavedMessage);
    expect(s.feed.first.post.id, old);
    expect(await repo.flags(old), ['wrong']);
  });
}
