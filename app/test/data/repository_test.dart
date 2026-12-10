import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/import/extracted_book.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

ExtractedBook threeChapters(String id) => ExtractedBook(
      bookId: id,
      title: 'Kafka',
      format: 'pdf',
      units: [for (var i = 0; i < 12; i++) TextUnit(bookId: id, index: i, chapter: i ~/ 4, label: 'p. ${i + 1}', text: 'text $i')],
      chapters: const [
        Chapter(index: 0, title: 'One', firstUnit: 0, lastUnit: 3),
        Chapter(index: 1, title: 'Two', firstUnit: 4, lastUnit: 7),
        Chapter(index: 2, title: 'Three', firstUnit: 8, lastUnit: 11),
      ],
    );

RawConcept raw(String name, List<int> units, [List<String> prereqs = const []]) =>
    RawConcept(name: name, summary: '$name summary', prerequisites: prereqs, units: units);

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;

  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
  });
  tearDown(() => repo.db.close());

  test('saveBook stores units and chapters', () async {
    final b = threeChapters('k');
    await repo.saveBook(b, filePath: 'D:/books/k.pdf');
    expect(await repo.chapters('k'), b.chapters);
    expect(await repo.units('k', from: 4, to: 7), b.units.sublist(4, 8));
    expect(await repo.unit('k', 11), b.units[11]);
    expect(await repo.unit('k', 12), isNull);
    expect(await repo.bookStatus('k'), 'importing');
    await repo.setBookStatus('k', 'mapping');
    expect(await repo.bookStatus('k'), 'mapping');
  });

  test('saveChapterConcepts merges same key within a book and marks the chapter mapped', () async {
    await repo.saveBook(threeChapters('k'), filePath: 'x');
    await repo.saveChapterConcepts('k', 0, [raw('Replicas', [3, 2])]);
    await repo.saveChapterConcepts('k', 1, [raw('Replica', [5])]);
    final map = await repo.loadMap();
    expect(map.concepts.keys, ['k:replica']);
    final c = map.concepts['k:replica']!;
    expect(c.name, 'Replicas');
    expect(c.summary, 'Replicas summary');
    expect(c.units, [2, 3, 5]);
    expect(await repo.firstUnmappedChapter('k'), 2);
  });

  test('prerequisites resolve by key within the same book in loadMap, even from a later chapter', () async {
    await repo.saveBook(threeChapters('k'), filePath: 'x');
    await repo.saveBook(threeChapters('d'), filePath: 'y');
    await repo.saveChapterConcepts('k', 0, [raw('ISR', [1], ['Leader Election', 'Networking basics'])]);
    await repo.saveChapterConcepts('k', 1, [raw('Leader elections', [5])]);
    await repo.saveChapterConcepts('d', 0, [raw('Networking basics', [0])]);
    final map = await repo.loadMap();
    expect(map.prereqsOf('k:isr'), {'k:leader election'});
  });

  test('firstUnmappedChapter returns the lowest unmapped index, null when all mapped', () async {
    await repo.saveBook(threeChapters('k'), filePath: 'x');
    expect(await repo.firstUnmappedChapter('k'), 0);
    await repo.saveChapterConcepts('k', 1, [raw('A', [5])]);
    expect(await repo.firstUnmappedChapter('k'), 0);
    await repo.saveChapterConcepts('k', 0, [raw('B', [1])]);
    await repo.saveChapterConcepts('k', 2, const []);
    expect(await repo.firstUnmappedChapter('k'), isNull);
  });

  test('saveChapterConcepts is atomic', () async {
    await repo.saveBook(threeChapters('k'), filePath: 'x');
    await expectLater(repo.saveChapterConcepts('k', 0, [raw('Good', [1]), raw('Empty', [])]), throwsArgumentError);
    expect((await repo.loadMap()).concepts, isEmpty);
    expect(await repo.firstUnmappedChapter('k'), 0);
  });
}
