import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../app/app_state_test.dart' show book, post;

final day0 = DateTime.utc(2026, 12, 12, 9);

Post quiz(String b, String concept) => Post.fromJson({
      ...post(b, concept, [2]).toJson(),
      'id': '$b:$concept#quiz',
      'kind': 'quiz',
      'quiz': {'question': 'q?', 'options': ['a', 'b'], 'answer': 1, 'explanation': 'e'},
    });

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;

  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    for (final id in ['k', 'd']) {
      await repo.saveBook(book(id, id), filePath: id);
      await repo.saveChapterConcepts(id, 0, const [
        RawConcept(name: 'Leader', summary: 's', prerequisites: [], units: [2]),
        RawConcept(name: 'Log', summary: 's', prerequisites: [], units: [0]),
      ]);
      await repo.setBookStatus(id, 'ready');
    }
    await repo.savePosts([post('k', 'leader', [2]), quiz('k', 'leader'), post('k', 'log', [0]), post('d', 'leader', [2]), quiz('d', 'leader')]);
  });
  tearDown(() => repo.db.close());

  test('seeing a concept schedules its check for the next day', () async {
    await repo.markPostSeen('k:leader#text', at: day0);
    expect(await repo.dueQuizzes(day0.add(const Duration(hours: 23))), isEmpty);
    final due = await repo.dueQuizzes(day0.add(const Duration(days: 1)));
    expect(due.map((p) => p.id), ['k:leader#quiz']);
  });

  test('an answered check is not due again the same day; correct means passed', () async {
    await repo.markPostSeen('k:leader#text', at: day0);
    final d1 = day0.add(const Duration(days: 1));
    await repo.recordAnswer('k:leader', true, d1);
    expect(await repo.dueQuizzes(d1.add(const Duration(hours: 5))), isEmpty);
    expect(await repo.dueQuizzes(d1.add(const Duration(days: 3))), hasLength(1));
    expect(await repo.passedConcepts(), {'k:leader'});
  });

  test('passed survives a later wrong answer; the box resets', () async {
    await repo.markPostSeen('k:leader#text', at: day0);
    await repo.recordAnswer('k:leader', true, day0);
    await repo.recordAnswer('k:leader', false, day0.add(const Duration(days: 3)));
    expect(await repo.passedConcepts(), {'k:leader'});
    expect(await repo.dueQuizzes(day0.add(const Duration(days: 4))), hasLength(1));
  });

  test('after the 14-day check a concept is never due again', () async {
    await repo.markPostSeen('k:leader#text', at: day0);
    for (var i = 0; i < 4; i++) {
      await repo.recordAnswer('k:leader', true, day0);
    }
    expect(await repo.dueQuizzes(day0.add(const Duration(days: 400))), isEmpty);
  });

  test('a concept without a quiz post is never due', () async {
    await repo.markPostSeen('k:log#text', at: day0);
    expect(await repo.dueQuizzes(day0.add(const Duration(days: 5))), isEmpty);
  });

  test("a paused book's checks don't come due", () async {
    await repo.markPostSeen('d:leader#text', at: day0);
    await repo.setPaused('d', true);
    expect(await repo.dueQuizzes(day0.add(const Duration(days: 2))), isEmpty);
  });

  test('at most the limit, oldest due first', () async {
    await repo.markPostSeen('d:leader#text', at: day0);
    await repo.markPostSeen('k:leader#text', at: day0.add(const Duration(hours: 1)));
    final due = await repo.dueQuizzes(day0.add(const Duration(days: 2)), limit: 1);
    expect(due.map((p) => p.id), ['d:leader#quiz']);
  });
}
