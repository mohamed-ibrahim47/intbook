import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/models_config.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:intbook/engine/quota.dart';
import 'package:intbook/import/extracted_book.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_provider.dart';

final now = DateTime.utc(2026, 12, 11, 12);
const models = ModelsConfig(geminiCheap: 'lite', geminiWriter: 'flash', geminiDaily: {'lite': 500, 'flash': 20});
final prompts = Prompts.fromStrings(
  {'map_chapter': 'M', 'write_posts': 'W', 'match_books': 'X'},
  {'map_chapter': {}, 'write_posts': {}, 'match_books': {}},
);

ExtractedBook book(String id, String title) => ExtractedBook(
      bookId: id,
      title: title,
      format: 'pdf',
      units: [for (var i = 0; i < 4; i++) TextUnit(bookId: id, index: i, chapter: 0, label: 'p. ${110 + i}', text: 'fact $i about things')],
      chapters: const [Chapter(index: 0, title: '1. C', firstUnit: 0, lastUnit: 3)],
    );

Post post(String book, String concept, List<int> units, {PostKind kind = PostKind.text}) => Post(
      id: '$book:$concept#${kind.name}',
      conceptId: '$book:$concept',
      bookId: book,
      kind: kind,
      language: 'en',
      source: SourceLabel.book,
      citations: [for (final u in units) Citation(bookId: book, unit: u, quote: 'fact $u about things')],
      title: concept,
      body: 'b',
      createdAt: now,
    );

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late AppServices services;

  Future<AppState> state({FakeProvider? provider, String? key}) async {
    final keys = MemoryKeyStore();
    if (key != null) await keys.write('gemini', key);
    services = AppServices(repo: repo, prompts: prompts, models: models, keys: keys, providerOverride: provider, now: () => now);
    final s = AppState(services);
    await s.refresh();
    return s;
  }

  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await repo.saveBook(book('k', 'Kafka Guide'), filePath: 'k');
    await repo.saveChapterConcepts('k', 0, const [
      RawConcept(name: 'Leader', summary: 's', prerequisites: [], units: [2, 3]),
      RawConcept(name: 'Log', summary: 's', prerequisites: [], units: [0]),
    ]);
    await repo.setBookStatus('k', 'ready');
  });
  tearDown(() => repo.db.close());

  test('models config reads engine/models.json shape', () {
    final m = ModelsConfig.fromJson(jsonDecode(
        '{"gemini":{"cheap":"a","writer":"b","dailyRequests":{"a":5,"b":2}}}') as Map<String, Object?>);
    expect((m.geminiCheap, m.geminiWriter), ('a', 'b'));
    expect(m.geminiDaily, {'a': 5, 'b': 2});
  });

  test('refresh builds feed items with book title, concept name and page range', () async {
    await repo.savePosts([post('k', 'leader', [2, 3]), post('k', 'log', [0])]);
    final s = await state();
    expect(s.feed.map((f) => (f.bookTitle, f.conceptName, f.pages)), [
      ('Kafka Guide', 'Leader', 'p. 112–113'),
      ('Kafka Guide', 'Log', 'p. 110'),
    ]);
    expect(s.books.single.title, 'Kafka Guide');
    expect(s.books.single.concepts, 2);
  });

  test('markSeen counts the concept as seen and keeps the post on screen (review C1)', () async {
    await repo.savePosts([post('k', 'leader', [2])]);
    final s = await state();
    await s.markSeen(s.feed.single.post.id);
    expect(s.feed.single.seen, isTrue);
    expect(s.books.single.seen, 1);
  });

  test('pausing a book hides its posts', () async {
    await repo.savePosts([post('k', 'leader', [2])]);
    final s = await state();
    await s.setPaused('k', true);
    expect(s.feed, isEmpty);
    expect(s.books.single.paused, isTrue);
    await s.setPaused('k', false);
    expect(s.feed, hasLength(1));
  });

  test('save toggles and flags are stored', () async {
    await repo.savePosts([post('k', 'leader', [2])]);
    final s = await state();
    final id = s.feed.single.post.id;
    await s.toggleSave(id);
    expect(s.feed.single.saved, isTrue);
    await s.toggleSave(id);
    expect(s.feed.single.saved, isFalse);
    await s.flag(id, 'the quote is wrong');
    expect(await repo.flags(id), ['the quote is wrong']);
  });

  test('quota line sums today\'s Gemini requests against the free limits', () async {
    await repo.addUsage('gemini', 'lite', windowKey(now), inputTokens: 1, outputTokens: 1);
    await repo.addUsage('gemini', 'flash', windowKey(now), inputTokens: 1, outputTokens: 1);
    final s = await state();
    expect(s.quotaLine, 'Today 2 / 520 free requests');
  });

  test('fill without a key reports noProvider and calls nothing', () async {
    final s = await state();
    await s.fill();
    expect(s.block, FeedBlock.noProvider);
  });

  test('fill with a provider writes posts and refreshes the feed', () async {
    final fake = FakeProvider({
      'write_posts': [
        jsonEncode({
          'items': [
            for (final (c, u) in [('k:log', 0), ('k:leader', 2)])
              {
                'concept': c,
                'post': {'kind': 'text', 'title': c, 'body': 'b', 'citations': [{'unit': u, 'quote': 'fact $u about things'}]},
                'quiz': {'question': 'q', 'options': ['a', 'b'], 'answer': 0, 'explanation': 'e', 'citations': [{'unit': u, 'quote': 'fact $u about things'}]},
                // The default filler also keeps 5 reels ready, so both concepts are asked for one.
                'reel': {'title': 'r', 'scenes': [{'caption': 'c', 'narration': 'n'}], 'citations': [{'unit': u, 'quote': 'fact $u about things'}]},
              }
          ]
        })
      ]
    });
    await repo.setSetting('matched:k', 'x');
    final s = await state(provider: fake);
    await s.fill();
    expect(s.feed, hasLength(2));
    expect(s.filling, isFalse);
    expect(s.lastFill!.written, 2);
  });

  test('empty feed explains why: no books, then mapping', () async {
    final s = await state(key: 'k3y');
    expect(s.block, FeedBlock.none); // concepts ready, posts just not written yet
    await repo.saveBook(book('m', 'Mapping Book'), filePath: 'm');
    await repo.setPaused('k', true);
    await s.refresh();
    expect(s.block, FeedBlock.mapping);
  });
}
