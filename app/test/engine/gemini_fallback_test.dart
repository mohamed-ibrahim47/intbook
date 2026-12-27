import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/gemini_provider.dart';
import 'package:intbook/engine/provider.dart';
import 'package:intbook/engine/quota.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'gemini_provider_test.dart' show flash, lite, ok, req, tooMany;

/// Phone test 2026-12-24: one bad moment at Google ended the whole fill while free requests were left.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late QuotaPlanner quota;
  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    quota = QuotaPlanner(repo, provider: 'gemini', dailyRequests: {lite: 500, flash: 20}, now: () => DateTime.utc(2026, 12, 24, 12));
  });
  tearDown(() => repo.db.close());

  GeminiProvider provider(MockClientHandler h) => GeminiProvider(
        apiKey: 'k3y-value',
        models: {ModelTier.cheap: lite, ModelTier.writer: flash},
        quota: quota,
        client: MockClient(h),
        backoff: (_) => Duration.zero,
        requestTimeout: const Duration(milliseconds: 50),
        maxRetryDelay: Duration.zero,
      );
  bool isFlash(http.Request r) => r.url.path.contains(flash);

  test('a dropped connection is retried', () async {
    var calls = 0;
    final r = await provider((_) async => ++calls == 1 ? throw http.ClientException('reset') : ok(['{}'])).complete(req());
    expect(r.json, '{}');
    expect(calls, 2);
  });

  test('a stalled request is retried', () async {
    var calls = 0;
    final r = await provider((_) => ++calls == 1 ? Completer<http.Response>().future : Future.value(ok(['{}']))).complete(req());
    expect(r.json, '{}');
  });

  test('an overloaded writer model falls back to the cheap one in the same request', () async {
    final r = await provider((q) async => isFlash(q) ? http.Response('{}', 503) : ok(['{}'])).complete(req());
    expect(r.model, lite);
  });

  test('the writer running out for the day carries on with the cheap model at once', () async {
    final r = await provider((q) async => isFlash(q) ? tooMany('GenerateRequestsPerDayPerProjectPerModel-FreeTier') : ok(['{}'])).complete(req());
    expect(r.model, lite);
    expect(await quota.canSpend(flash, Purpose.posts), isFalse);
  });

  test('a refused key is not tried on the other model', () async {
    var calls = 0;
    await expectLater(
        provider((_) async {
          calls++;
          return http.Response('{}', 403);
        }).complete(req()),
        throwsA(isA<ProviderError>()));
    expect(calls, 1);
  });
}
