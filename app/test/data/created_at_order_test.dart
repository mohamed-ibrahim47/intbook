import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../app/app_state_test.dart' show book;

Post at(String id, DateTime t) => Post(
    id: id, conceptId: 'k:c', bookId: 'k', kind: PostKind.text, language: 'en', source: SourceLabel.book, citations: const [], title: id, body: 'b', createdAt: t);

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('posts come out in time order even when one falls on a whole millisecond', () async {
    final repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    addTearDown(repo.db.close);
    await repo.saveBook(book('k', 'K'), filePath: 'k');
    final t = DateTime.utc(2026, 12, 12, 8);
    // "z" sorts after "a" by id, so only the time decides.
    await repo.savePosts([at('a-later', t.add(const Duration(microseconds: 20))), at('z-first', t)]);
    expect((await repo.readyPosts(kinds: const [PostKind.text])).map((p) => p.id), ['z-first', 'a-later']);
  });
}
