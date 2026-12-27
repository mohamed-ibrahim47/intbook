import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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

  Future<AppState> seenYesterday() async {
    final s = AppState(AppServices(repo: repo, prompts: prompts, models: models, keys: MemoryKeyStore(), now: () => clock));
    await s.refresh();
    await s.markSeen('k:leader#text');
    clock = clock.add(const Duration(days: 1));
    await s.resumed(); // the next day: the app comes back to the foreground
    return s;
  }

  test('a check due today is listed with its concept and pages', () async {
    final s = await seenYesterday();
    expect(s.checks.map((c) => (c.post.id, c.conceptName, c.pages)), [('k:leader#quiz', 'Leader', 'p. 112')]);
  });

  test('a correct answer passes the concept; the card stays, with its next date, until a pull', () async {
    final s = await seenYesterday();
    await s.answer('k:leader#quiz', 1);
    expect(await repo.passedConcepts(), {'k:leader'});
    expect(s.checks.single.answered, 1);
    await s.refresh();
    expect(s.checks.single.answered, 1);
    expect(s.checks.single.readAt, DateTime.utc(2026, 12, 12, 9));
    expect(s.checks.single.nextCheck, clock.add(const Duration(days: 3)));
    await s.pull();
    expect(s.checks, isEmpty);
    await s.refresh();
    expect(s.checks, isEmpty);
  });

  test('a wrong answer does not pass and comes back tomorrow', () async {
    final s = await seenYesterday();
    await s.answer('k:leader#quiz', 0);
    expect(await repo.passedConcepts(), isEmpty);
    expect(s.checks.single.nextCheck, clock.add(const Duration(days: 1)));
    await s.pull();
    clock = clock.add(const Duration(days: 1));
    await s.resumed();
    expect(s.checks, hasLength(1));
  });

  test('checks alone keep the feed from looking empty', () async {
    final s = await seenYesterday();
    await s.pull();
    expect(s.feed, isEmpty);
    expect(s.block, FeedBlock.none);
  });
}
