import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/gemini_provider.dart';
import 'package:intbook/engine/json_call.dart';
import 'package:intbook/engine/provider.dart';
import 'package:intbook/engine/quota.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const lite = 'gemini-3.5-flash-lite', flash = 'gemini-3.8-flash';
const schema = {'type': 'object'};

AiRequest grounded() =>
    const AiRequest(task: 'write_history', system: 'S', user: 'U', schema: schema, tier: ModelTier.writer, webSearch: true);

http.Response answer(String text, {List<Map<String, String>> web = const []}) => http.Response(
    jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': text}
            ]
          },
          if (web.isNotEmpty)
            'groundingMetadata': {
              'groundingChunks': [
                for (final w in web) {'web': w}
              ]
            },
        }
      ],
      'usageMetadata': {'promptTokenCount': 10, 'candidatesTokenCount': 5},
    }),
    200);

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late QuotaPlanner quota;

  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    quota = QuotaPlanner(repo, provider: 'gemini', dailyRequests: {lite: 500, flash: 20}, now: () => DateTime.utc(2026, 12, 12, 12));
  });
  tearDown(() => repo.db.close());

  GeminiProvider provider(Future<http.Response> Function(http.Request) h) => GeminiProvider(
      apiKey: 'k', models: {ModelTier.cheap: lite, ModelTier.writer: flash}, quota: quota, client: MockClient(h), backoff: (_) => Duration.zero);

  test('a web-search request sends the google_search tool and no JSON schema', () async {
    late Map body;
    await provider((r) async {
      body = jsonDecode(r.body) as Map;
      return answer('{}');
    }).complete(grounded());
    expect(body['tools'], [
      {'google_search': {}}
    ]);
    expect(body['generationConfig'], isNot(contains('responseJsonSchema')));
    expect(body['generationConfig'], isNot(contains('responseMimeType')));
  });

  test('ordinary requests are unchanged', () async {
    late Map body;
    await provider((r) async {
      body = jsonDecode(r.body) as Map;
      return answer('{}');
    }).complete(const AiRequest(task: 'write_posts', system: 'S', user: 'U', schema: schema, tier: ModelTier.writer));
    expect(body.containsKey('tools'), isFalse);
    expect(body['generationConfig']['responseJsonSchema'], schema);
  });

  test('sources come from grounding metadata, deduped, at most 5', () async {
    final res = await provider((r) async => answer('{}', web: [
          {'uri': 'https://a.example/1', 'title': 'A'},
          {'uri': 'https://a.example/1', 'title': 'A again'},
          for (var i = 0; i < 6; i++) {'uri': 'https://b.example/$i', 'title': 'B$i'},
        ])).complete(grounded());
    expect(res.sources.map((s) => s.url), ['https://a.example/1', 'https://b.example/0', 'https://b.example/1', 'https://b.example/2', 'https://b.example/3']);
    expect(res.sources.first.title, 'A');
  });

  test('a refused search tool is retried once without it; no sources', () async {
    final bodies = <Map>[];
    final res = await provider((r) async {
      bodies.add(jsonDecode(r.body) as Map);
      if (bodies.length == 1) {
        return http.Response(jsonEncode({'error': {'code': 400, 'message': 'Tool use with a response mime type: application/json is unsupported'}}), 400);
      }
      return answer('{"items":[]}');
    }).complete(grounded());
    expect(bodies, hasLength(2));
    expect(bodies[1].containsKey('tools'), isFalse);
    expect(bodies[1]['generationConfig']['responseJsonSchema'], schema);
    expect(res.sources, isEmpty);
    expect(await quota.requestsToday(flash), 1);
  });

  test('another 400 is not retried', () async {
    var calls = 0;
    await expectLater(
        provider((r) async {
          calls++;
          return http.Response(jsonEncode({'error': {'code': 400, 'message': 'Invalid argument'}}), 400);
        }).complete(grounded()),
        throwsA(isA<ProviderError>()));
    expect(calls, 1);
  });

  group('extractJson', () {
    test('strips a json fence', () => expect(extractJson('```json\n{"a":1}\n```'), '{"a":1}'));
    test('drops prose around the object', () => expect(extractJson('Here you go:\n{"a":{"b":2}}\nHope it helps.'), '{"a":{"b":2}}'));
    test('leaves plain JSON alone', () => expect(extractJson(' {"a":1} '), '{"a":1}'));
  });
}
