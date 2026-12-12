import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/concept_map.dart';
import 'package:intbook/core/map_model.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/map_model_test.dart' show c, kafkaAndDdia;
import '../data/quiz_repository_test.dart' show quiz;
import 'app_state_test.dart' show book, models, post, prompts;

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  var clock = DateTime.utc(2026, 12, 12, 9);

  setUp(() async {
    clock = DateTime.utc(2026, 12, 12, 9);
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await repo.saveBook(book('k', 'Kafka Guide'), filePath: 'k');
    await repo.saveChapterConcepts('k', 0, const [RawConcept(name: 'Leader', summary: 's', prerequisites: [], units: [2])]);
    await repo.setBookStatus('k', 'ready');
    await repo.savePosts([post('k', 'leader', [2]), quiz('k', 'leader')]);
  });
  tearDown(() => repo.db.close());

  AppState newState() => AppState(AppServices(repo: repo, prompts: prompts, models: models, keys: MemoryKeyStore(), now: () => clock));

  Future<int> box() async => (await repo.db.query('quiz_state', where: 'concept_id = ?', whereArgs: ['k:leader'])).single['box'] as int;

  Future<AppState> dueToday() async {
    final s = newState();
    await s.refresh();
    await s.markSeen('k:leader#text');
    clock = clock.add(const Duration(days: 1));
    final next = newState(); // next day: the app starts again
    await next.refresh();
    return next;
  }

  group('I-1: one answer per check', () {
    test('a double tap on the right answer moves one box', () async {
      final s = await dueToday();
      await Future.wait([s.answer('k:leader#quiz', 1), s.answer('k:leader#quiz', 1)]);
      expect(await box(), 1);
    });

    test('wrong then right in quick succession stays wrong', () async {
      final s = await dueToday();
      await Future.wait([s.answer('k:leader#quiz', 0), s.answer('k:leader#quiz', 1)]);
      expect(await repo.passedConcepts(), isEmpty);
      expect(s.checks.single.answered, 0);
    });

    test('the card shows the answer before the database work finishes', () async {
      final s = await dueToday();
      final pending = s.answer('k:leader#quiz', 1);
      expect(s.checks.single.answered, 1);
      await pending;
    });
  });

  group('I-3: new checks do not push the feed down mid-session', () {
    test('a check that comes due during a session waits for a pull', () async {
      final s = newState();
      await s.refresh();
      await s.markSeen('k:leader#text');
      clock = clock.add(const Duration(days: 1));
      await s.refresh();
      expect(s.checks, isEmpty);
      await s.pull();
      expect(s.checks, hasLength(1));
    });

    test('coming back to the app loads checks that came due while it was away', () async {
      final s = newState();
      await s.refresh();
      await s.markSeen('k:leader#text');
      clock = clock.add(const Duration(days: 1));
      await s.resumed();
      expect(s.checks, hasLength(1));
    });
  });

  group('I-2: next is something the feed will teach', () {
    MapModel build(ConceptMap map, {Set<String> dropped = const {}, Set<String> notReady = const {}}) => MapModel.build(
        map: map, seen: const {}, passed: const {}, chapterOf: const {}, chapterTitles: const {}, dropped: dropped, notReadyBooks: notReady);

    test('a dropped concept is never next and does not block', () {
      final m = build(kafkaAndDdia(), dropped: {'k:log'}, notReady: {'d'});
      expect(m.nextId, 'k:leader');
    });

    test('a book still mapping never holds next', () {
      final m = build(kafkaAndDdia(), notReady: {'d'}); // d sorts first, so without the rule it would win
      expect(m.nextId, 'k:log');
    });
  });

  group('I-4: the map stays cheap', () {
    test('a 2,000-concept cycle lays out quickly', () {
      final ids = [for (var i = 0; i < 2000; i++) 'b:n$i'];
      final map = ConceptMap(
          concepts: {for (var i = 0; i < 2000; i++) ids[i]: c('b', 'n$i', i)},
          // Each concept needs the one after it: chains against reading order are the slow case for
          // round-based relaxation (one step per round; ~360 ms here before the fix).
          prereqs: {for (var i = 0; i < 2000; i++) ids[i]: {ids[(i + 1) % 2000]}});
      MapModel build() => MapModel.build(map: map, seen: const {}, passed: const {}, chapterOf: const {}, chapterTitles: const {});
      build(); // warm the JIT: the first call measures compilation, not the layout
      // Best of three: the full suite runs files in parallel, so one sample is noisy. The old
      // round-based loop took ~360 ms at best here; the topological pass ~40 ms.
      var best = 1 << 30;
      late MapModel m;
      for (var i = 0; i < 3; i++) {
        final sw = Stopwatch()..start();
        m = build();
        if (sw.elapsedMilliseconds < best) best = sw.elapsedMilliseconds;
      }
      expect(m.nodes, hasLength(2000));
      expect(best, lessThan(150));
    });

    test('refresh reuses the map model when nothing it shows changed', () async {
      final s = newState();
      await s.refresh();
      final before = s.mapModel;
      await s.toggleSave('k:leader#text');
      expect(identical(s.mapModel, before), isTrue);
      await s.markSeen('k:leader#text');
      expect(identical(s.mapModel, before), isFalse);
    });
  });
}
