import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/gemini_provider.dart';
import 'package:intbook/engine/provider.dart';
import 'package:intbook/engine/quota.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const key = 'AIzaSECRET-test-key';
const lite = 'gemini-3.5-flash-lite', flash = 'gemini-3.8-flash';
const schema = {'type': 'object', 'properties': {'concepts': {'type': 'array'}}};

AiRequest req({String task = 'write_posts', ModelTier tier = ModelTier.writer}) =>
    AiRequest(task: task, system: 'SYSTEM', user: 'USER TEXT', schema: schema, tier: tier);

http.Response ok(List<String> parts, {int prompt = 1200, int out = 300}) => http.Response(
    jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [for (final p in parts) {'text': p}]
          }
        }
      ],
      'usageMetadata': {'promptTokenCount': prompt, 'candidatesTokenCount': out},
    }),
    200);

http.Response tooMany(String quotaId, {String? retryDelay}) => http.Response(
    jsonEncode({
      'error': {
        'code': 429,
        'status': 'RESOURCE_EXHAUSTED',
        'message': 'Quota exceeded',
        'details': [
          {
            '@type': 'type.googleapis.com/google.rpc.QuotaFailure',
            'violations': [
              {'quotaId': quotaId}
            ]
          },
          if (retryDelay != null) {'@type': 'type.googleapis.com/google.rpc.RetryInfo', 'retryDelay': retryDelay},
        ],
      }
    }),
    429);

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late QuotaPlanner quota;
  final now = DateTime.utc(2026, 12, 10, 12);

  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    quota = QuotaPlanner(repo, provider: 'gemini', dailyRequests: {lite: 500, flash: 20}, now: () => now);
  });
  tearDown(() => repo.db.close());

  GeminiProvider provider(Future<http.Response> Function(http.Request) handler) => GeminiProvider(
        apiKey: key,
        models: {ModelTier.cheap: lite, ModelTier.writer: flash},
        quota: quota,
        client: MockClient(handler),
        backoff: (_) => Duration.zero,
      );

  test('sends key in header, never in the URL', () async {
    late http.Request seen;
    await provider((r) async {
      seen = r;
      return ok(['{}']);
    }).complete(req());
    expect(seen.url.toString(), isNot(contains('key=')));
    expect(seen.url.toString(), 'https://generativelanguage.googleapis.com/v1beta/models/$flash:generateContent');
    expect(seen.headers['x-goog-api-key'], key);
  });

  test('body carries system instruction, user text and JSON schema', () async {
    late Map body;
    await provider((r) async {
      body = jsonDecode(r.body) as Map;
      return ok(['{}']);
    }).complete(req());
    expect(body['systemInstruction']['parts'][0]['text'], 'SYSTEM');
    expect(body['contents'][0]['parts'][0]['text'], 'USER TEXT');
    expect(body['generationConfig']['responseMimeType'], 'application/json');
    expect(body['generationConfig']['responseJsonSchema'], schema);
  });

  test('joins text parts and reads usage', () async {
    final r = await provider((_) async => ok(['{"a":', '1}'])).complete(req());
    expect(r.json, '{"a":1}');
    expect((r.inputTokens, r.outputTokens, r.model), (1200, 300, flash));
    expect(await quota.requestsToday(flash), 1);
  });

  test('per-day 429 throws QuotaExhausted and marks the model', () async {
    final p = provider((_) async => tooMany('GenerateRequestsPerDayPerProjectPerModel-FreeTier'));
    await expectLater(p.complete(req(tier: ModelTier.cheap)),
        throwsA(isA<QuotaExhausted>().having((e) => e.resetsAt, 'resetsAt', DateTime.utc(2026, 12, 11, 8))));
    expect(await quota.canSpend(lite, Purpose.posts), isFalse);
  });

  test('per-minute 429 retries then succeeds', () async {
    var calls = 0;
    final r = await provider((_) async {
      calls++;
      return calls == 1 ? tooMany('GenerateRequestsPerMinutePerProjectPerModel-FreeTier', retryDelay: '0s') : ok(['{"ok":1}']);
    }).complete(req());
    expect(r.json, '{"ok":1}');
    expect(calls, 2);
  });

  test('per-minute 429 three times in a row becomes a ProviderError', () async {
    var calls = 0;
    await expectLater(
        provider((_) async {
          calls++;
          return tooMany('GenerateRequestsPerMinutePerProjectPerModel-FreeTier');
        }).complete(req(tier: ModelTier.cheap)),
        throwsA(isA<ProviderError>().having((e) => e.status, 'status', 429)));
    expect(calls, 3);
  });

  test('writer tier falls back to cheap when writer is exhausted for the day', () async {
    await quota.markExhausted(flash);
    late Uri url;
    final r = await provider((req) async {
      url = req.url;
      return ok(['{}']);
    }).complete(req());
    expect(url.path, endsWith('$lite:generateContent'));
    expect(r.model, lite);
  });

  test('map requests use the map share of the cheap model', () async {
    final q = QuotaPlanner(repo, provider: 'gemini', dailyRequests: {lite: 1, flash: 20}, now: () => now);
    var calls = 0;
    final p = GeminiProvider(
        apiKey: key,
        models: {ModelTier.cheap: lite, ModelTier.writer: flash},
        quota: q,
        client: MockClient((_) async {
          calls++;
          return ok(['{}']);
        }));
    await expectLater(p.complete(req(task: 'map_chapter', tier: ModelTier.cheap)), throwsA(isA<QuotaExhausted>()));
    expect(calls, 0); // floor(1 * 0.6) == 0 map requests allowed
  });

  test('planner refusing both models throws QuotaExhausted without any HTTP call', () async {
    await quota.markExhausted(flash);
    await quota.markExhausted(lite);
    var calls = 0;
    await expectLater(
        provider((_) async {
          calls++;
          return ok(['{}']);
        }).complete(req()),
        throwsA(isA<QuotaExhausted>()));
    expect(calls, 0);
  });

  test('a blocked answer with no candidates is a ProviderError', () async {
    await expectLater(
        provider((_) async => http.Response(jsonEncode({'promptFeedback': {'blockReason': 'SAFETY'}}), 200)).complete(req()),
        throwsA(isA<ProviderError>()));
  });

  test('validateKey true on 200 from GET /models, false on 400/403', () async {
    late http.Request seen;
    expect(
        await provider((r) async {
          seen = r;
          return http.Response('{"models":[]}', 200);
        }).validateKey(),
        isTrue);
    expect(seen.method, 'GET');
    expect(seen.url.path, '/v1beta/models');
    expect(await provider((_) async => http.Response('{}', 400)).validateKey(), isFalse);
    expect(await provider((_) async => http.Response('{}', 403)).validateKey(), isFalse);
  });

  test('the key never appears in exception messages', () async {
    try {
      await provider((_) async => http.Response('{"error":{"message":"bad key $key"}}', 400)).complete(req());
      fail('expected ProviderError');
    } on ProviderError catch (e) {
      expect(e.toString(), isNot(contains(key)));
      expect(e.status, 400);
    }
  });
}
