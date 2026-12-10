import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/book_importer.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/import/extracted_book.dart';
import 'package:intbook/import/pdf_extractor.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/epub_fixture.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late Directory tmp, store;

  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    tmp = Directory.systemTemp.createTempSync('intbook_import_');
    store = Directory(p.join(tmp.path, 'books'))..createSync();
  });
  tearDown(() async {
    await repo.db.close();
    tmp.deleteSync(recursive: true);
  });

  File write(String name, List<int> bytes) => File(p.join(tmp.path, name))..writeAsBytesSync(bytes);

  test('an EPUB is copied under its hash id and saved', () async {
    final bytes = buildEpub(title: 'Hard Parts', chapters: [('1. Intro', '<p>hello world</p>')]);
    final f = write('hard parts.epub', bytes);
    final id = await BookImporter(repo: repo, booksDir: store).importFile(f.path);
    expect(id, sha256.convert(bytes).toString().substring(0, 16));
    expect(File(p.join(store.path, '$id.epub')).existsSync(), isTrue);
    expect((await repo.books()).single.title, 'Hard Parts');
    expect((await repo.chapters(id)).single.title, '1. Intro');
  });

  test('the same file twice is refused', () async {
    final f = write('a.epub', buildEpub(title: 'A', chapters: [('C', '<p>text here</p>')]));
    final importer = BookImporter(repo: repo, booksDir: store);
    await importer.importFile(f.path);
    await expectLater(importer.importFile(f.path),
        throwsA(isA<ImportError>().having((e) => e.message, 'message', contains('already in your library'))));
  });

  Future<void> refused(String name, List<int> bytes, String text, {Future<ExtractedBook> Function(String, String)? extract}) async {
    final f = write(name, bytes);
    await expectLater(BookImporter(repo: repo, booksDir: store, extract: extract).importFile(f.path),
        throwsA(isA<ImportError>().having((e) => e.message, 'message', contains(text))));
    expect(await repo.books(), isEmpty);
    expect(store.listSync(), isEmpty);
  }

  test('a broken EPUB is refused and nothing is stored', () => refused('bad.epub', 'nope'.codeUnits, 'could not be read'));

  test('an image-only PDF is refused', () => refused('scan.pdf', [1, 2, 3], 'no text layer',
      extract: (_, _) async => throw ImageOnlyPdfException(12)));

  test('other file types are refused', () => refused('notes.txt', [1], 'PDF and EPUB'));

  test('a book with no text is refused', () => refused('empty.pdf', [9], 'no text',
      extract: (path, id) async => ExtractedBook(bookId: id, title: 'E', format: 'pdf', units: const <TextUnit>[], chapters: const [])));
}
