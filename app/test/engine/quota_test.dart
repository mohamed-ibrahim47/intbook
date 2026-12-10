import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/provider.dart';
import 'package:intbook/engine/quota.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

AiResponse resp(String model) => AiResponse(json: '{}', model: model, inputTokens: 100, outputTokens: 20);

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late DateTime now;
  QuotaPlanner planner() =>
      QuotaPlanner(repo, provider: 'gemini', dailyRequests: {'lite': 10}, now: () => now);

  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    now = DateTime.utc(2026, 12, 10, 12);
  });
  tearDown(() => repo.db.close());

  test('map stops at 60% of the daily limit, posts go on to the full limit', () async {
    final q = planner();
    for (var i = 0; i < 5; i++) {
      await q.record(resp('lite'));
    }
    expect(await q.canSpend('lite', Purpose.map), isTrue); // 6th map request
    await q.record(resp('lite'));
    expect(await q.canSpend('lite', Purpose.map), isFalse); // 7th refused
    expect(await q.canSpend('lite', Purpose.posts), isTrue);
    for (var i = 0; i < 4; i++) {
      await q.record(resp('lite'));
    }
    expect(await q.requestsToday('lite'), 10);
    expect(await q.canSpend('lite', Purpose.posts), isFalse);
  });

  test('usage resets after Pacific midnight', () async {
    final q = planner();
    for (var i = 0; i < 10; i++) {
      await q.record(resp('lite'));
    }
    expect(await q.canSpend('lite', Purpose.posts), isFalse);
    now = DateTime.utc(2026, 12, 11, 8); // midnight PST
    expect(await q.requestsToday('lite'), 0);
    expect(await q.canSpend('lite', Purpose.posts), isTrue);
  });

  test('markExhausted refuses the model until the next reset', () async {
    final q = planner();
    await q.markExhausted('lite');
    expect(await q.canSpend('lite', Purpose.posts), isFalse);
    expect(q.nextReset(), DateTime.utc(2026, 12, 11, 8));
    now = DateTime.utc(2026, 12, 11, 8, 1);
    expect(await q.canSpend('lite', Purpose.posts), isTrue);
  });

  test('a model with no daily limit is never refused', () async {
    final q = planner();
    for (var i = 0; i < 50; i++) {
      await q.record(resp('claude-x'));
    }
    expect(await q.canSpend('claude-x', Purpose.map), isTrue);
  });

  test('tokens are recorded per model and window', () async {
    final q = planner();
    await q.record(resp('lite'));
    await q.record(resp('lite'));
    final u = await repo.usage('gemini', 'lite', windowKey(now));
    expect((u.requests, u.inputTokens, u.outputTokens), (2, 200, 40));
  });
}
