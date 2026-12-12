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
}
