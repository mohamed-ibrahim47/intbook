import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/asker.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:intbook/import/extracted_book.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../data/quiz_repository_test.dart' show quiz;
import '../support/fake_provider.dart';
import 'app_state_test.dart' show book, models, now, post;

final _prompts = Prompts.fromStrings(
  {'map_chapter': 'M', 'write_posts': 'W', 'match_books': 'X', askTask: 'A'},
  {'map_chapter': {}, 'write_posts': {}, 'match_books': {}, askTask: {}},
);

Post _more(String concept, String angle, int minute) => Post.fromJson({
      ...post('k', concept, [2]).toJson(),
      'id': 'k:$concept#$angle',
      'angle': angle,
      'createdAt': now.add(Duration(minutes: minute)).toIso8601String(),
    });

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;

  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await repo.saveBook(book('k', 'Kafka Guide'), filePath: 'k');
    await repo.saveChapterConcepts('k', 0, const [
      RawConcept(name: 'Leader', summary: 's', prerequisites: [], units: [2]),
      RawConcept(name: 'Log', summary: 's', prerequisites: [], units: [0]),
    ]);
    await repo.setBookStatus('k', 'ready');
    await repo.setSetting('matched:k', 'x');
  });
  tearDown(() => repo.db.close());

  Future<AppState> state([FakeProvider? ai]) async {
    final s = AppState(AppServices(repo: repo, prompts: _prompts, models: models, keys: MemoryKeyStore(), providerOverride: ai, now: () => now));
    await s.refresh();
    return s;
  }

  test('Got it: the post stays, counts as read, and is still marked after a restart', () async {
    await repo.savePosts([post('k', 'leader', [2])]);
    var s = await state();
    expect(s.knowsGotIt, isFalse);
    await s.setGotIt('k:leader#text', true);
    expect((s.feed.single.gotIt, s.feed.single.seen, s.knowsGotIt), (true, true, true));
    expect(await repo.seenConcepts(), {'k:leader'});
    s = await state();
    expect((await s.thread('k:leader')).single.gotIt, isTrue);
    await s.setGotIt('k:leader#text', false);
    expect((await s.thread('k:leader')).single.gotIt, isFalse);
    expect(await repo.seenConcepts(), {'k:leader'}); // read is read
  });

  test('a thread is the lesson, then its follow-ups; quick checks and other ideas stay out', () async {
    await repo.savePosts([_more('leader', 'pitfall', 2), post('k', 'leader', [2]), _more('leader', 'example', 1), quiz('k', 'leader'), post('k', 'log', [0])]);
    final s = await state();
    expect((await s.thread('k:leader')).map((f) => f.post.id), ['k:leader#text', 'k:leader#example', 'k:leader#pitfall']);
    expect({for (final f in s.feed) f.post.id: f.others}, {'k:leader#text': 2, 'k:leader#example': 2, 'k:leader#pitfall': 2, 'k:log#text': 0});
  });

  test('topics follow what was read, whatever the Map tab is filtered to', () async {
    await repo.saveBook(book('d', 'DDIA'), filePath: 'd');
    await repo.saveChapterConcepts('d', 0, const [RawConcept(name: 'Lag', summary: 's', prerequisites: [], units: [1])]);
    await repo.savePosts([post('k', 'leader', [2])]);
    final s = await state();
    await s.setMapBook('d');
    await s.markSeen('k:leader#text');
    expect(s.topics.map((t) => (t.bookId, t.done, t.total)), [('k', 1, 2), ('d', 0, 1)]);
    expect(s.topicOf('k:log')!.bookId, 'k');
    await s.setPaused('k', true);
    expect(s.topics.map((t) => t.bookId), ['d']);
  });

  test('a book of image names: circles, path and book name are readable, with nothing to import again', () async {
    await repo.saveBook(
        ExtractedBook(
            bookId: 's',
            title: 'Microsoft Word - Kubernetes_notes.doc',
            format: 'epub',
            units: [for (var i = 0; i < 4; i++) TextUnit(bookId: 's', index: i, chapter: i, label: '§ img_0$i', text: 'fact $i about things')],
            chapters: [for (var i = 0; i < 4; i++) Chapter(index: i, title: 'img_0$i', firstUnit: i, lastUnit: i)]),
        filePath: 's');
    await repo.saveChapterConcepts('s', 0, const [
      RawConcept(name: 'Pod', summary: 's', prerequisites: [], units: [0]),
      RawConcept(name: 'Service', summary: 's', prerequisites: ['Pod'], units: [1]),
      RawConcept(name: 'Ingress', summary: 's', prerequisites: ['Service'], units: [2]),
    ]);
    await repo.savePosts([post('s', 'pod', [0])]);
    final s = await state();
    expect([for (final t in s.topics) if (t.bookId == 's') (t.title, t.total)], [('Pod', 3)]);
    expect([for (final t in s.mapModel!.path) if (t.bookId == 's') t.title], ['Pod']);
    expect((s.feed.single.bookTitle, s.feed.single.pages), ('Kubernetes notes', ''));
  });

  test('Ask: the answer joins the thread, can be saved and removed, and never enters the feed', () async {
    await repo.savePosts([post('k', 'leader', [2])]);
    final s = await state(FakeProvider({
      askTask: [
        jsonEncode({'found': true, 'answer': 'The leader.', 'citations': [{'unit': 2, 'quote': 'fact 2 about things'}]})
      ]
    }));
    expect(s.canAsk, isTrue);
    final r = await s.ask('k:leader', 'Who takes writes?');
    expect((r.message, r.answer!.body), ('', 'The leader.'));
    expect((await s.thread('k:leader')).map((f) => f.post.kind), [PostKind.text, PostKind.answer]);
    expect(s.feed.map((f) => f.post.kind), [PostKind.text]);
    expect(s.feed.single.others, 1);
    await s.toggleSave(r.answer!.id);
    expect((await s.savedItems()).single.post.id, r.answer!.id);
    await s.removeAnswer(r.answer!.id);
    expect(await s.thread('k:leader'), hasLength(1));
    expect(await s.savedItems(), isEmpty);
  });

  test('Ask without a key says so and sends nothing', () async {
    final s = await state();
    expect(s.canAsk, isFalse);
    expect((await s.ask('k:leader', 'q?')).message, contains('Set up an AI key'));
  });

  test('an old reel opened from Saved joins the reels once', () async {
    final s = await state();
    final reel = FeedItem(
        post: Post.fromJson({...post('k', 'leader', [2], kind: PostKind.text).toJson(), 'id': 'r', 'kind': 'reel', 'scenes': [{'caption': 'c', 'narration': 'n'}]}),
        bookTitle: 'K', conceptName: 'L', pages: '', seen: true);
    s.showReel(reel);
    s.showReel(reel);
    expect(s.reels, hasLength(1));
  });

  test('a text post keeps its diagram; an unusable one is dropped, not the post', () {
    final json = post('k', 'leader', [2]).toJson();
    final good = Post.fromJson({
      ...json,
      'diagram': {
        'nodes': [{'id': 'a', 'label': 'A'}, {'id': 'b', 'label': 'B'}],
        'edges': [{'from': 'a', 'to': 'b'}]
      }
    });
    expect(good.diagram!.nodes, hasLength(2));
    expect(Post.fromJson(good.toJson()), good);
    expect(Post.fromJson({...json, 'diagram': {'nodes': [{'id': 1}], 'edges': []}}).diagram, isNull);
    expect(Post.fromJson({...json, 'diagram': {'nodes': [{'id': 'a'}], 'edges': []}}).diagram, isNull);
  });
}
