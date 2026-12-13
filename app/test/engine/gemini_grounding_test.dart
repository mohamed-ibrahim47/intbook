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

  test('a history request never uses Google Search grounding (its terms forbid storing results): plain JSON request', () async {
    late Map body;
    final res = await provider((r) async {
      body = jsonDecode(r.body) as Map;
      return answer('{}');
    }).complete(grounded());
    expect(body.containsKey('tools'), isFalse);
    expect(body['generationConfig']['responseJsonSchema'], schema);
    expect(res.sources, isEmpty);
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

  group('extractJson', () {
    test('strips a json fence', () => expect(extractJson('```json\n{"a":1}\n```'), '{"a":1}'));
    test('drops prose around the object', () => expect(extractJson('Here you go:\n{"a":{"b":2}}\nHope it helps.'), '{"a":{"b":2}}'));
    test('leaves plain JSON alone', () => expect(extractJson(' {"a":1} '), '{"a":1}'));
  });
}
