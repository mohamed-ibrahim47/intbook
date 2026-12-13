import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/data/database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Directory dir;
  late String path;
  setUp(() {
    dir = Directory('D:/dev/tmp').createTempSync('intbook-db-');
    path = '${dir.path}/intbook.db';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('a v1 library opened by a later version runs each migration once, in order, and keeps its rows', () async {
    var db = await openIntbookDb(path);
    await db.insert('settings', {'key': 'history', 'value': '1'});
    await db.close();

    final ran = <int>[];
    final migrations = <int, Migration>{
      2: (tx) async {
        ran.add(2);
        await tx.execute('ALTER TABLE settings ADD COLUMN note TEXT');
      },
      3: (tx) async {
        ran.add(3);
        await tx.update('settings', {'note': 'kept'});
      },
    };
    db = await openIntbookDb(path, version: 3, migrations: migrations);
    expect(ran, [2, 3]);
    expect(await db.query('settings'), [
      {'key': 'history', 'value': '1', 'note': 'kept'}
    ]);
    await db.close();

    db = await openIntbookDb(path, version: 3, migrations: migrations);
    expect(ran, [2, 3]); // already at 3: nothing runs again
    await db.close();
  });

  test('a library from a newer IntBook is refused, not wiped', () async {
    final db = await openIntbookDb(path, version: 2, migrations: {2: (tx) async {}});
    await db.insert('settings', {'key': 'k', 'value': 'v'});
    await db.close();
    await expectLater(openIntbookDb(path), throwsA(isA<StateError>().having((e) => e.message, 'message', 'This library was made by a newer IntBook. Update the app.')));
    final raw = await databaseFactoryFfi.openDatabase(path);
    expect(await raw.query('settings'), hasLength(1));
    await raw.close();
  });

  test('a migration that rebuilds a table the SQLite way keeps its child rows; foreign keys are on after open (M11 review I-1)', () async {
    var db = await openIntbookDb(path);
    await db.insert('books', {'id': 'k', 'title': 'K', 'format': 'pdf', 'file_path': 'k', 'added_at': '2026-12-13', 'status': 'ready'});
    await db.insert('units', {'book_id': 'k', 'idx': 0, 'chapter': 0, 'label': 'p. 1', 'text': 't'});
    await db.close();
    db = await openIntbookDb(path, version: 2, migrations: {
      2: (tx) async {
        await tx.execute('''CREATE TABLE books_new(
          id TEXT PRIMARY KEY, title TEXT NOT NULL, format TEXT NOT NULL, file_path TEXT NOT NULL,
          added_at TEXT NOT NULL, status TEXT NOT NULL, paused INTEGER NOT NULL DEFAULT 0)''');
        await tx.execute('INSERT INTO books_new SELECT * FROM books');
        await tx.execute('DROP TABLE books');
        await tx.execute('ALTER TABLE books_new RENAME TO books');
      },
    });
    expect(await db.query('units'), hasLength(1));
    expect((await db.rawQuery('PRAGMA foreign_keys')).single.values.single, 1);
    await db.close();
  });
}
