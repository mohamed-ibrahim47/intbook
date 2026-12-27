import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/feed_filler.dart';
import 'package:intbook/engine/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../engine/more_writer_test.dart' show ModelLikeProvider, morePrompts, readyBook;
import 'app_state_test.dart' show models;

/// Phone test 2026-12-24: the reader should never have to refresh to keep reading.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late ModelLikeProvider ai;
  late AppState s;
  var now = DateTime.utc(2026, 12, 24, 12);

  setUp(() async {
    now = DateTime.utc(2026, 12, 24, 12);
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await readyBook(repo, 'k', 30);
    ai = ModelLikeProvider();
    s = AppState(AppServices(repo: repo, prompts: morePrompts, models: models, keys: MemoryKeyStore(), providerOverride: ai, now: () => now));
    await s.refresh();
  });
  tearDown(() async {
    s.dispose();
    await repo.db.close();
  });

  Future<void> settled() async {
    for (var i = 0; i < 400; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      if (!s.filling) return;
    }
    fail('the fill never finished');
  }

  Iterable<FeedItem> unread() => s.feed.where((f) => !f.seen);

  test('reading writes more without a refresh, and read posts stay in place', () async {
    await s.fill();
    await settled();
    final first = s.feed.first.post.id;
    for (var i = 0; i < 40; i++) {
      await s.markSeen(unread().first.post.id);
      await settled();
    }
    expect(s.feed.first.post.id, first);
    expect(unread().length, greaterThanOrEqualTo(lowPosts));
    expect(s.feed.length, greaterThan(50));
  });

  test('skimming to the end writes further ahead, up to a limit', () async {
    await s.fill();
    await settled();
    final before = unread().length;
    s.nearEnd();
    await settled();
    expect(unread().length, greaterThan(before));
    for (var i = 0; i < 10; i++) {
      s.nearEnd();
      await settled();
    }
    final requests = ai.requests.length;
    s.nearEnd();
    await settled();
    expect(ai.requests, hasLength(requests));
  });

  test('a failed fill plans its own retry, waiting longer each time', () async {
    ai.down = true;
    final waits = <Duration>[];
    for (var i = 0; i < 6; i++) {
      await s.fill();
      waits.add(s.retryAt!.difference(now));
    }
    expect(waits, [...retryDelays, retryDelays.last]);
    expect(s.errorText, contains('Next try at'));
    expect(s.errorText, isNot(contains('ProviderError')));
    ai.down = false;
    await s.fill();
    await settled();
    expect(s.retryAt, isNull);
    expect(s.feed, isNotEmpty);
  });

  test('the planned retry really runs, with no tap', () async {
    ai.down = true;
    // The same timer, with the 30 s wait cut to 50 ms.
    await runZoned(() => s.fill(),
        zoneSpecification: ZoneSpecification(
            createTimer: (self, parent, zone, d, f) => parent.createTimer(zone, d == retryDelays.first ? const Duration(milliseconds: 50) : d, f)));
    expect(s.feed, isEmpty);
    ai.down = false;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await settled();
    expect(s.feed, isNotEmpty);
  });

  test('scrolling does not hammer a server that just failed; coming back to the app tries at once', () async {
    ai.down = true;
    await s.fill();
    final n = ai.requests.length;
    s.nearEnd();
    await settled();
    expect(ai.requests, hasLength(n));
    ai.down = false;
    await s.resumed();
    await settled();
    expect(s.feed, isNotEmpty);
  });

  test('a refused key is not retried: only the reader can fix it', () async {
    s = AppState(AppServices(repo: repo, prompts: morePrompts, models: models, keys: MemoryKeyStore(), providerOverride: _Refused(), now: () => now));
    await s.refresh();
    await s.fill();
    expect(s.lastFill!.keyRejected, isTrue);
    expect(s.retryAt, isNull);
  });

  test('used-up quota plans the next fill just after the reset', () async {
    s = AppState(AppServices(
        repo: repo, prompts: morePrompts, models: models, keys: MemoryKeyStore(), providerOverride: _NoQuota(now.add(const Duration(hours: 3))), now: () => now));
    await s.refresh();
    await s.fill();
    expect(s.retryAt, now.add(const Duration(hours: 3, minutes: 1)));
  });

  test('a post that left with a pull does not come back from a refresh already under way', () async {
    await s.fill();
    await settled();
    final id = s.feed.first.post.id;
    await s.setGotIt(id, true);
    await settled();
    final slow = s.refresh();
    await Future.wait([slow, s.pull(), s.refresh()]);
    await settled();
    expect(s.feed.map((f) => f.post.id), isNot(contains(id)));
  });

  test('a pull is done when the feed is laid out anew: the writing goes on behind it', () async {
    await s.fill();
    await settled();
    for (final f in [...s.feed]) {
      await repo.markPostSeen(f.post.id, at: now);
    }
    await s.refresh();
    final gate = ai.gate = Completer<void>();
    await s.pull().timeout(const Duration(seconds: 2)); // it used to last as long as the writing
    expect(s.filling, isTrue);
    expect(s.feed, isEmpty);
    // A pull while the app is writing works too: a post that is read by now leaves.
    ai.gate = null;
    gate.complete();
    await settled();
    ai.gate = Completer<void>();
    unawaited(s.fill());
    final id = s.feed.first.post.id;
    await s.setGotIt(id, true);
    var told = 0;
    s.addListener(() => told++);
    await s.pull().timeout(const Duration(seconds: 2));
    expect(s.feed.map((f) => f.post.id), isNot(contains(id)));
    expect(told, greaterThan(0));
    ai.gate!.complete();
    ai.gate = null;
    await settled();
  });

  test('a paid Claude key keeps one lesson per concept, as its price estimate says', () async {
    await repo.setSetting('provider', 'claude');
    expect((await s.services.filler())!.moreRounds, 0);
    await repo.setSetting('provider', 'gemini');
    expect((await s.services.filler())!.moreRounds, 3);
  });

  test('FillResult.retryable covers failures the app can wait out', () {
    expect(const FillResult(errors: ['x']).retryable, isTrue);
    expect(const FillResult(errors: ['x'], keyRejected: true).retryable, isFalse);
    expect(const FillResult().retryable, isFalse);
  });
}

class _Refused implements AiProvider {
  @override
  String get id => 'x';
  @override
  Future<AiResponse> complete(AiRequest r) async => throw ProviderError('no', status: 403);
  @override
  Future<bool> validateKey() async => false;
}

class _NoQuota implements AiProvider {
  _NoQuota(this.until);
  final DateTime until;
  @override
  String get id => 'x';
  @override
  Future<AiResponse> complete(AiRequest r) async => throw QuotaExhausted('m', until);
  @override
  Future<bool> validateKey() async => true;
}
