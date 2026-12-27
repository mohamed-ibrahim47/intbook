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

import 'gemini_provider_test.dart' show flash, lite, ok, req;

/// Phone test 2026-12-25: with a slow writer model the app stood still, one 90 s wait after another.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  setUp(() async => repo = Repository(await openIntbookDb(inMemoryDatabasePath)));
  tearDown(() => repo.db.close());

  final asked = <String>[];
  GeminiProvider provider(MockClientHandler h) {
    asked.clear();
    return GeminiProvider(
      apiKey: 'k3y-value',
      models: {ModelTier.cheap: lite, ModelTier.writer: flash},
      quota: QuotaPlanner(repo, provider: 'gemini', dailyRequests: {lite: 500, flash: 20}, now: () => DateTime.utc(2026, 12, 25, 12)),
      client: MockClient((r) {
        asked.add(r.url.path.contains(flash) ? flash : lite);
        return h(r);
      }),
      backoff: (_) => Duration.zero,
      requestTimeout: const Duration(milliseconds: 50),
      maxRetryDelay: Duration.zero,
    );
  }

  Future<http.Response> slowFlash(http.Request r) =>
      r.url.path.contains(flash) ? Completer<http.Response>().future : Future.value(ok(['{}']));

  test('a writer model that does not answer in time hands over to the fast one after one wait', () async {
    final r = await provider(slowFlash).complete(req());
    expect(r.model, lite);
    expect(asked, [flash, lite]);
  });

  test('and is left alone for the rest of the fill', () async {
    final p = provider(slowFlash);
    await p.complete(req());
    asked.clear();
    await p.complete(req());
    expect(asked, [lite]);
  });

  test('offline: the other model is not tried', () async {
    await expectLater(provider((_) async => throw http.ClientException('offline')).complete(req()), throwsA(isA<ProviderError>()));
    expect(asked, isNot(contains(lite)));
  });
}
