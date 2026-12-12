import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/feed_filler.dart';
import 'package:intbook/engine/gemini_provider.dart';
import 'package:intbook/engine/history_writer.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:intbook/engine/provider.dart';
import 'package:intbook/engine/quota.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_provider.dart';
import 'feed_filler_test.dart' show book;

const lite = 'gemini-3.5-flash-lite', flash = 'gemini-3.8-flash';
final prompts = Prompts.fromStrings(
  {'map_chapter': 'M', 'write_posts': 'W', 'match_books': 'X', 'write_history': 'H'},
  {'map_chapter': {}, 'write_posts': {}, 'match_books': {}, 'write_history': {}},
);

const kip = WebSource(title: 'KIP', url: 'https://example.org/kip');
const compaction = WebSource(title: 'Compaction docs', url: 'https://example.org/compaction');

String history(List<(String, String)> items) => jsonEncode({
      'items': [
        for (final (id, body) in items) {'concept': id, 'title': 't', 'body': body}
      ]
    });

Post taught(String concept) => Post(
    id: 'k:$concept#text',
    conceptId: 'k:$concept',
    bookId: 'k',
    kind: PostKind.text,
    language: 'en',
    source: SourceLabel.book,
    citations: const [Citation(bookId: 'k', unit: 0, quote: 'q')],
    title: concept,
    body: 'b',
    createdAt: DateTime.utc(2026, 12, 12));

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await repo.saveBook(book('k', 3), filePath: 'k');
    await repo.saveChapterConcepts('k', 0, [
      for (var i = 0; i < 3; i++) RawConcept(name: 'c$i', summary: 's', prerequisites: const [], units: [i])
    ]);
    await repo.setBookStatus('k', 'ready');
    await repo.setSetting('matched:k', 'x');
  });
  tearDown(() => repo.db.close());

  group('I-1: each history card gets only the sources behind its own text', () {
    const isrBody = 'Kafka added the in-sync replica set so one slow broker could not stall every producer write.';
    const compactionBody = 'Log compaction keeps the latest value for each key so a topic can serve as a durable table.';

    test('two cards, one grounded: only that one is 🌐', () async {
      final fake = FakeProvider({'write_history': [history([('k:c0', isrBody), ('k:c1', compactionBody)])]},
          webSources: const [compaction], webSpans: const [GroundedSpan(text: 'keeps the latest value for each key so a topic', sources: [compaction])]);
      final map = await repo.loadMap();
      final posts = await HistoryWriter(provider: fake, prompts: prompts, repo: repo).write([map.concepts['k:c0']!, map.concepts['k:c1']!]);
      final byId = {for (final p in posts) p.conceptId: p};
      expect(byId['k:c1']!.source, SourceLabel.web);
      expect(byId['k:c1']!.links, [compaction]);
      expect(byId['k:c0']!.source, SourceLabel.general);
      expect(byId['k:c0']!.links, isEmpty);
    });

    test('a single card keeps all the answer\'s sources', () async {
      final fake = FakeProvider({'write_history': [history([('k:c0', isrBody)])]}, webSources: const [kip]);
      final map = await repo.loadMap();
      final p = (await HistoryWriter(provider: fake, prompts: prompts, repo: repo).write([map.concepts['k:c0']!])).single;
      expect(p.links, [kip]);
    });

    test('Gemini grounding supports become spans with their sources', () async {
      final quota = QuotaPlanner(repo, provider: 'gemini', dailyRequests: {lite: 500, flash: 20}, now: () => DateTime.utc(2026, 12, 12, 12));
      final g = GeminiProvider(
          apiKey: 'k',
          models: {ModelTier.cheap: lite, ModelTier.writer: flash},
          quota: quota,
          backoff: (_) => Duration.zero,
          client: MockClient((_) async => http.Response(
              jsonEncode({
                'candidates': [
                  {
                    'content': {
                      'parts': [
                        {'text': '{"items":[]}'}
                      ]
                    },
                    'groundingMetadata': {
                      'groundingChunks': [
                        {'web': {'uri': kip.url, 'title': kip.title}},
                        {'web': {'uri': compaction.url, 'title': compaction.title}},
                      ],
                      'groundingSupports': [
                        {'segment': {'startIndex': 0, 'endIndex': 5, 'text': 'about compaction'}, 'groundingChunkIndices': [1]},
                      ],
                    },
                  }
                ],
              }),
              200)));
      final res = await g.complete(const AiRequest(task: 'write_history', system: 'S', user: 'U', schema: {}, tier: ModelTier.writer, webSearch: true));
      expect(res.spans.single.text, 'about compaction');
      expect(res.spans.single.sources, [compaction]);
    });
  });

  group('I-2: a concept that never gets a history card is given up', () {
    test('after three misses the fill stops asking for it', () async {
      await repo.savePosts([taught('c0'), taught('c1'), taught('c2')]);
      await repo.setSetting('history', '1');
      FeedFiller filler(FakeProvider p) => FeedFiller(provider: p, prompts: prompts, repo: repo, target: 2, reelTarget: 0);
      await filler(FakeProvider({'write_history': [history([('k:c1', 'b')])]})).fill();
      for (var i = 0; i < 2; i++) {
        final f = FakeProvider({'write_history': [history(const [])]});
        await filler(f).fill();
        expect(f.requests.single.user, contains('- k:c0 |'));
      }
      final last = FakeProvider({});
      await filler(last).fill();
      expect(last.requests, isEmpty);
    });
  });

  group('I-5: a daily limit on a grounded call does not use up the writer model', () {
    test('retried without search; the model stays usable', () async {
      final quota = QuotaPlanner(repo, provider: 'gemini', dailyRequests: {lite: 500, flash: 20}, now: () => DateTime.utc(2026, 12, 12, 12));
      final bodies = <Map>[];
      final g = GeminiProvider(
          apiKey: 'k',
          models: {ModelTier.cheap: lite, ModelTier.writer: flash},
          quota: quota,
          backoff: (_) => Duration.zero,
          client: MockClient((r) async {
            bodies.add(jsonDecode(r.body) as Map);
            if (bodies.length == 1) {
              return http.Response(
                  jsonEncode({
                    'error': {
                      'code': 429,
                      'message': 'Quota exceeded for search grounding',
                      'details': [
                        {
                          '@type': 'type.googleapis.com/google.rpc.QuotaFailure',
                          'violations': [
                            {'quotaId': 'SearchGroundingRequestsPerDayPerProject'}
                          ]
                        }
                      ]
                    }
                  }),
                  429);
            }
            return http.Response(jsonEncode({'candidates': [{'content': {'parts': [{'text': '{"items":[]}'}]}}]}), 200);
          }));
      final res = await g.complete(const AiRequest(task: 'write_history', system: 'S', user: 'U', schema: {}, tier: ModelTier.writer, webSearch: true));
      expect(res.sources, isEmpty);
      expect(bodies, hasLength(2));
      expect(bodies[1].containsKey('tools'), isFalse);
      expect(await quota.canSpend(flash, Purpose.posts), isTrue);
    });
  });
}
