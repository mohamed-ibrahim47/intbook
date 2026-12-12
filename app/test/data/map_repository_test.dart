import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/import/extracted_book.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('concept chapters come from their first unit; chapter titles keyed book#index', () async {
    final repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    addTearDown(repo.db.close);
    await repo.saveBook(
        ExtractedBook(
          bookId: 'k',
          title: 'K',
          format: 'pdf',
          units: [for (var i = 0; i < 6; i++) TextUnit(bookId: 'k', index: i, chapter: i < 3 ? 0 : 1, label: 'p. $i', text: 't$i')],
          chapters: const [Chapter(index: 0, title: '1. Logs', firstUnit: 0, lastUnit: 2), Chapter(index: 1, title: '2. Leaders', firstUnit: 3, lastUnit: 5)],
        ),
        filePath: 'k');
    await repo.saveChapterConcepts('k', 0, const [RawConcept(name: 'Log', summary: 's', prerequisites: [], units: [1, 2])]);
    await repo.saveChapterConcepts('k', 1, const [RawConcept(name: 'Leader', summary: 's', prerequisites: [], units: [5, 3])]);
    expect(await repo.conceptChapters(), {'k:log': 0, 'k:leader': 1});
    expect(await repo.chapterTitles(), {'k#0': '1. Logs', 'k#1': '2. Leaders'});
  });
}
