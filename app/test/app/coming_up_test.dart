import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/feed_filler.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../engine/more_writer_test.dart' show ModelLikeProvider, morePrompts, readyBook;
import 'app_state_test.dart' show models;

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await readyBook(repo, 'k', 30);
  });
  tearDown(() => repo.db.close());

  test('ideas already in the map are readable while the first request is still out', () async {
    final gate = Completer<void>();
    final ai = ModelLikeProvider()..gate = gate; // holds every request until released
    final s = AppState(AppServices(repo: repo, prompts: morePrompts, models: models, keys: MemoryKeyStore(), providerOverride: ai));
    addTearDown(s.dispose);
    await s.refresh();
    expect(s.comingUp, hasLength(30));
    expect(s.comingUp.first.name, isNotEmpty);
    expect(s.comingUp.first.source, contains(' · '));
    expect(ai.requests, isEmpty);

    final run = s.fill();
    while (s.stage == null) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(s.stage!.step, isIn([FillStep.writing, FillStep.linking]));
    expect(s.stageSince, isNotNull);

    gate.complete();
    await run;
    for (var i = 0; i < 400 && s.filling; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(s.stage, isNull);
    expect(s.feed, isNotEmpty);
    expect(s.comingUp.length, lessThanOrEqualTo(comingUpAfterPosts));
    final written = {for (final f in s.feed) f.post.conceptId};
    expect(s.comingUp.where((c) => written.contains(c.id)), isEmpty);
  });

  test('a paused book lists nothing', () async {
    await repo.setPaused('k', true);
    final s = AppState(AppServices(repo: repo, prompts: morePrompts, models: models, keys: MemoryKeyStore(), providerOverride: ModelLikeProvider()));
    addTearDown(s.dispose);
    await s.refresh();
    expect(s.comingUp, isEmpty);
  });
}
