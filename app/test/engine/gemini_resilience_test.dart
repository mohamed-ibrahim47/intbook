import 'dart:async';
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

const req = AiRequest(task: 'write_posts', system: 'S', user: 'U', schema: {}, tier: ModelTier.cheap);
final okBody = jsonEncode({
  'candidates': [
    {
      'content': {
        'parts': [
          {'text': '{}'}
        ]
      }
    }
  ],
  'usageMetadata': {'promptTokenCount': 1, 'candidatesTokenCount': 1},
});

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  setUp(() async => repo = Repository(await openIntbookDb(inMemoryDatabasePath)));
  tearDown(() => repo.db.close());

  GeminiProvider provider(MockClientHandler h, {Duration timeout = const Duration(seconds: 5)}) => GeminiProvider(
        apiKey: 'k3y-value',
        models: {ModelTier.cheap: 'lite', ModelTier.writer: 'flash'},
        quota: QuotaPlanner(repo, provider: 'gemini', dailyRequests: const {}),
        client: MockClient(h),
        backoff: (_) => Duration.zero,
        requestTimeout: timeout,
        maxRetryDelay: const Duration(milliseconds: 1),
      );

  test('503 overload is retried, then succeeds', () async {
    var calls = 0;
    final r = await provider((_) async => ++calls == 1 ? http.Response('{"error":{"message":"overloaded"}}', 503) : http.Response(okBody, 200))
        .complete(req);
    expect(r.json, '{}');
    expect(calls, 2);
  });

  test('repeated 500s end as a transient ProviderError', () async {
    await expectLater(provider((_) async => http.Response('{}', 500)).complete(req),
        throwsA(isA<ProviderError>().having((e) => e.transient, 'transient', isTrue)));
  });

  test('a stalled request times out as a transient ProviderError', () async {
    await expectLater(
        provider((_) => Completer<http.Response>().future, timeout: const Duration(milliseconds: 50)).complete(req),
        throwsA(isA<ProviderError>().having((e) => e.transient, 'transient', isTrue)));
  });

  test('a huge retryDelay is capped', () async {
    var calls = 0;
    final r = await provider((_) async => ++calls == 1
        ? http.Response(
            jsonEncode({
              'error': {
                'code': 429,
                'details': [
                  {'@type': 'type.googleapis.com/google.rpc.RetryInfo', 'retryDelay': '3600s'}
                ]
              }
            }),
            429)
        : http.Response(okBody, 200)).complete(req);
    expect(r.json, '{}');
  });

  test('a 400 bad answer is not transient', () async {
    await expectLater(provider((_) async => http.Response('{}', 400)).complete(req),
        throwsA(isA<ProviderError>().having((e) => e.transient, 'transient', isFalse)));
  });
}
