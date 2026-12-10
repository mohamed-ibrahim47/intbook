import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/import/extracted_book.dart';

TextUnit u(int i, {int chapter = 0}) =>
    TextUnit(bookId: 'b', index: i, chapter: chapter, label: 'p. ${i + 1}', text: 'text $i');

void main() {
  test('TextUnit json round trip keeps every field', () {
    final x = TextUnit(bookId: 'kafka', index: 7, chapter: 2, label: 'p. 97', text: 'ISR\nreplicas');
    expect(TextUnit.fromJson(x.toJson()), x);
  });

  test('Chapter json round trip keeps every field', () {
    const x = Chapter(index: 3, title: '5. Replication', firstUnit: 10, lastUnit: 20);
    expect(Chapter.fromJson(x.toJson()), x);
  });

  test('Citation json round trip keeps every field', () {
    const x = Citation(bookId: 'ddia', unit: 151, quote: 'leader-based replication');
    expect(Citation.fromJson(x.toJson()), x);
  });

  test('ExtractedBook json round trip keeps every field', () {
    final x = ExtractedBook(
      bookId: 'b',
      title: 'T',
      format: 'pdf',
      units: [u(0), u(1), u(2, chapter: 1)],
      chapters: const [
        Chapter(index: 0, title: 'A', firstUnit: 0, lastUnit: 1),
        Chapter(index: 1, title: 'B', firstUnit: 2, lastUnit: 2),
      ],
    );
    expect(ExtractedBook.fromJson(x.toJson()), x);
  });

  group('chapters must cover units', () {
    ExtractedBook make(List<Chapter> chapters) =>
        ExtractedBook(bookId: 'b', title: 'T', format: 'pdf', units: [u(0), u(1), u(2), u(3)], chapters: chapters);

    test('a gap throws', () {
      expect(
          () => make(const [
                Chapter(index: 0, title: 'A', firstUnit: 0, lastUnit: 1),
                Chapter(index: 1, title: 'B', firstUnit: 3, lastUnit: 3),
              ]),
          throwsArgumentError);
    });
    test('an overlap throws', () {
      expect(
          () => make(const [
                Chapter(index: 0, title: 'A', firstUnit: 0, lastUnit: 2),
                Chapter(index: 1, title: 'B', firstUnit: 2, lastUnit: 3),
              ]),
          throwsArgumentError);
    });
    test('not reaching the last unit throws', () {
      expect(() => make(const [Chapter(index: 0, title: 'A', firstUnit: 0, lastUnit: 2)]), throwsArgumentError);
    });
    test('exact cover is accepted', () {
      expect(
          make(const [
            Chapter(index: 0, title: 'A', firstUnit: 0, lastUnit: 1),
            Chapter(index: 1, title: 'B', firstUnit: 2, lastUnit: 3),
          ]).chapters.length,
          2);
    });
  });
}
