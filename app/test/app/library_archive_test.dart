import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/library_archive.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../engine/feed_filler_test.dart' show book;
import 'app_state_test.dart' show post;

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository from, to;
  late Directory root, fromBooks, toBooks;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('intbook-archive-');
    fromBooks = Directory(p.join(root.path, 'a'))..createSync();
    toBooks = Directory(p.join(root.path, 'b'))..createSync();
    // Two real files: two in-memory opens would share one single-instance database.
    from = Repository(await openIntbookDb(p.join(root.path, 'from.db')));
    to = Repository(await openIntbookDb(p.join(root.path, 'to.db')));
    final file = File(p.join(fromBooks.path, 'k.pdf'))..writeAsBytesSync(utf8.encode('%PDF fake book bytes'));
    await from.saveBook(book('k', 3), filePath: file.path);
    await from.saveChapterConcepts('k', 0, [
      for (var i = 0; i < 3; i++) RawConcept(name: 'c$i', summary: 's', prerequisites: const [], units: [i])
    ]);
    await from.setBookStatus('k', 'ready');
    await from.savePosts([post('k', 'c0', [0]), post('k', 'c1', [1])]);
    await from.markPostSeen('k:c0#text', at: DateTime.utc(2026, 12, 12, 9));
    await from.toggleSaved('k:c1#text');
    await from.setSetting('language', 'ar');
    await from.setSetting('fill_lock', 'ui|2026-12-12T10:00:00Z');
  });
  tearDown(() async {
    await from.db.close();
    await to.db.close();
    await root.delete(recursive: true);
  });

  Future<List<int>> export() => exportArchive(from, now: DateTime.utc(2026, 12, 12, 10));

  test('round trip: books, posts, progress, quiz schedule and settings arrive', () async {
    await to.setSetting('theme', 'light'); // replaced
    await importArchive(to, toBooks, await export());
    expect((await to.books()).map((b) => b.title), ['Book k']);
    expect((await to.loadMap()).concepts.keys, containsAll(['k:c0', 'k:c1', 'k:c2']));
    expect(await to.seenConcepts(), {'k:c0'});
    expect(await to.savedPostIds(), {'k:c1#text'});
    expect(await to.db.query('quiz_state'), hasLength(1));
    expect(await to.setting('language'), 'ar');
    expect(await to.setting('theme'), isNull);
    expect(await to.setting('fill_lock'), isNull); // a lock from the other phone means nothing here
    expect((await to.unit('k', 1))!.text, contains('fact number 1'));
  });

  test('book files come along and point at this phone\'s books folder', () async {
    await importArchive(to, toBooks, await export());
    final row = (await to.db.query('books', columns: ['file_path'])).single;
    expect(p.dirname(row['file_path'] as String), toBooks.path);
    expect(File(row['file_path'] as String).readAsStringSync(), '%PDF fake book bytes');
  });

  test('the archive holds a manifest and never a key', () async {
    final bytes = await export();
    final zip = ZipDecoder().decodeBytes(bytes);
    final manifest = jsonDecode(utf8.decode(zip.findFile('manifest.json')!.content as List<int>)) as Map;
    expect(manifest['format'], 'intbook-library');
    expect(manifest['schemaVersion'], 1);
    expect(zip.files.map((f) => f.name), containsAll(['manifest.json', 'data.json', 'books/k.pdf']));
    final text = latin1.decode(bytes, allowInvalid: true);
    expect(text, isNot(contains('key.gemini')));
  });

  group('a bad file changes nothing', () {
    Future<void> expectRejected(List<int> bytes, String message) async {
      await to.setSetting('theme', 'light');
      await expectLater(importArchive(to, toBooks, bytes), throwsA(isA<ArchiveError>().having((e) => e.message, 'message', message)));
      expect(await to.setting('theme'), 'light');
      expect(toBooks.listSync(), isEmpty);
    }

    List<int> zipOf(Map<String, String> files) {
      final a = Archive();
      for (final e in files.entries) {
        a.addFile(ArchiveFile.bytes(e.key, utf8.encode(e.value)));
      }
      return ZipEncoder().encodeBytes(a);
    }

    test('not a zip', () => expectRejected(utf8.encode('hello'), 'This file is not an IntBook library.'));
    test('a zip from something else', () => expectRejected(zipOf({'readme.txt': 'x'}), 'This file is not an IntBook library.'));
    test('from a newer IntBook', () => expectRejected(
        zipOf({'manifest.json': jsonEncode({'format': 'intbook-library', 'schemaVersion': 2}), 'data.json': '{}'}),
        'This library comes from a newer IntBook. Update the app first.'));
    test('a book file name that climbs out of the folder', () async {
      final a = ZipDecoder().decodeBytes(await export());
      final evil = Archive();
      for (final f in a.files) {
        evil.addFile(f.name == 'books/k.pdf' ? ArchiveFile.bytes('books/../../evil.pdf', f.content as List<int>) : f);
      }
      await expectRejected(ZipEncoder().encodeBytes(evil), 'This file is not an IntBook library.');
    });
    test('a book id that climbs out of a folder: ids end up in the names of image files', () async {
      final a = ZipDecoder().decodeBytes(await export());
      for (final id in ['../../evil', r'..\evil', '/evil', '']) {
        final evil = Archive();
        for (final f in a.files) {
          if (f.name != 'data.json') {
            evil.addFile(f);
            continue;
          }
          final data = jsonDecode(utf8.decode(f.content as List<int>)) as Map;
          ((data['books'] as List).single as Map)['id'] = id;
          for (final rows in data.values) {
            for (final r in rows as List) {
              if ((r as Map).containsKey('book_id')) r['book_id'] = id; // everywhere, so only the id itself is wrong
            }
          }
          evil.addFile(ArchiveFile.bytes('data.json', utf8.encode(jsonEncode(data))));
        }
        await expectRejected(ZipEncoder().encodeBytes(evil), 'This file is not an IntBook library.');
      }
    });
  });

  test('an old book file that cannot be deleted does not fail an import that already happened (M8 review I-2)', () async {
    final stale = File(p.join(toBooks.path, 'old.pdf'))..writeAsStringSync('old');
    final open = stale.openSync(mode: FileMode.append); // Windows refuses to delete an open file
    addTearDown(open.closeSync);
    await importArchive(to, toBooks, await export());
    expect((await to.books()).map((b) => b.title), ['Book k']);
  });

  test('multi-megabyte books round trip (M8 review I-1)', () async {
    final rnd = Random(1); // incompressible, like a real PDF
    final big = File(p.join(fromBooks.path, 'k.pdf'))..writeAsBytesSync(List.generate(6 << 20, (_) => rnd.nextInt(256)));
    final bytes = await export();
    expect(bytes.length, greaterThan(1 << 20));
    await importArchive(to, toBooks, bytes);
    expect(File(p.join(toBooks.path, 'k.pdf')).lengthSync(), big.lengthSync());
  });

  test('an export while posts are being written still imports cleanly', () async {
    final writing = from.savePosts([post('k', 'c2', [2])]);
    final bytes = await export();
    await writing;
    await importArchive(to, toBooks, bytes);
    expect(await to.books(), hasLength(1));
  });
}
