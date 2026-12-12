import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../app/app_state_test.dart' show book, post;

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await repo.saveBook(book('k', 'K'), filePath: 'k');
    await repo.saveChapterConcepts('k', 0, const [
      RawConcept(name: 'A', summary: 's', prerequisites: [], units: [0]),
      RawConcept(name: 'B', summary: 's', prerequisites: [], units: [1]),
      RawConcept(name: 'C', summary: 's', prerequisites: [], units: [2]),
    ]);
    await repo.savePosts([post('k', 'a', [0]), post('k', 'b', [1]), post('k', 'c', [2])]);
  });
  tearDown(() => repo.db.close());

  Future<List<String>> saved() async => [for (final p in await repo.savedPosts()) p.conceptId];

  test('saved posts are listed newest save first, seen ones included', () async {
    await repo.toggleSaved('k:a#text', at: DateTime.utc(2026, 12, 12, 9));
    await repo.toggleSaved('k:b#text', at: DateTime.utc(2026, 12, 12, 10));
    await repo.markPostSeen('k:a#text');
    expect(await saved(), ['k:b', 'k:a']);
  });

  test('unsaving removes it', () async {
    await repo.toggleSaved('k:a#text');
    await repo.toggleSaved('k:a#text');
    expect(await saved(), isEmpty);
  });

  test('dropped and flagged posts are not listed', () async {
    await repo.toggleSaved('k:a#text');
    await repo.toggleSaved('k:b#text');
    await repo.db.update('posts', {'status': 'flagged'}, where: 'id = ?', whereArgs: ['k:a#text']);
    await repo.db.update('posts', {'status': 'dropped'}, where: 'id = ?', whereArgs: ['k:b#text']);
    expect(await saved(), isEmpty);
    expect(PostKind.values, isNotEmpty);
  });
}
