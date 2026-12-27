import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/import/pdf_extractor.dart';
import 'package:intbook/import/pdf_source.dart';

import '../support/fake_pdf_source.dart';

OutlineEntry o(String title, int page, [int depth = 0]) => OutlineEntry(title: title, pageIndex: page, depth: depth);
List<String> titlesAndRanges(List<Chapter> cs) => [for (final c in cs) '${c.title} ${c.firstUnit}-${c.lastUnit}'];
String page(int n) => 'x' * n;

void main() {
  group('chaptersFromOutline', () {
    test('uses depth-0 entries when few entries look like chapters', () {
      final cs = chaptersFromOutline(
          [o('Preface', 0), o('1. Meet Kafka', 4), o('Topics', 5, 1), o('2. Installing', 20)], 30);
      expect(titlesAndRanges(cs), ['Preface 0-3', '1. Meet Kafka 4-19', '2. Installing 20-29']);
    });

    test('chapters nested under Parts are found (DDIA shape)', () {
      final cs = chaptersFromOutline([
        o('Preface', 14),
        o('Part I. Foundations of Data Systems', 22),
        o('1. Reliable, Scalable, and Maintainable Applications', 24, 1),
        o('2. Data Models and Query Languages', 40, 1),
        o('Part II. Distributed Data', 60),
        o('5. Replication', 62, 1),
        o('Index', 90),
      ], 100);
      expect(titlesAndRanges(cs), [
        'Front matter 0-23',
        '1. Reliable, Scalable, and Maintainable Applications 24-39',
        '2. Data Models and Query Languages 40-61',
        '5. Replication 62-89',
        'Index 90-99',
      ]);
    });

    test('"Chapter N." titles and roman-numeral Parts at depth 0 (Kafka / Database Internals shape)', () {
      final cs = chaptersFromOutline([
        o('Foreword', 13),
        o('I. Storage Engines', 18),
        o('Chapter 1. Meet Kafka', 23),
        o('Chapter 2. Installing Kafka', 39),
        o('II. Distributed Systems', 50),
        o('Chapter 3. Producers', 52),
        o('Appendix A. Installing on Other OSes', 70),
      ], 80);
      expect(titlesAndRanges(cs), [
        'Front matter 0-22',
        'Chapter 1. Meet Kafka 23-38',
        'Chapter 2. Installing Kafka 39-51',
        'Chapter 3. Producers 52-69',
        'Appendix A. Installing on Other OSes 70-79',
      ]);
    });

    test('empty outline falls back to 20-unit windows', () {
      expect(titlesAndRanges(chaptersFromOutline(const [], 45)), ['Part 1 0-19', 'Part 2 20-39', 'Part 3 40-44']);
    });

    test('outline entries out of order or past the end are ignored', () {
      final cs = chaptersFromOutline([o('A', 0), o('B', 10), o('Back', 5), o('Gone', 99), o('No page', -1)], 20);
      expect(titlesAndRanges(cs), ['A 0-9', 'B 10-19']);
    });
  });

  group('printedPageNumber', () {
    test('reads an O\'Reilly footer "Title | 97"', () {
      expect(printedPageNumber('Followers don’t serve clients.\nReplication | 97'), '97');
    });
    test('reads a footer "28 | Chapter 2: …"', () {
      expect(printedPageNumber('text\n28 | Chapter 2: Data Models and Query Languages\n'), '28');
    });
    test('reads a roman-numeral header on the first line', () {
      expect(printedPageNumber('xii | Preface\nWho should read this book'), 'xii');
    });
    test('ignores a bar in the middle of the page', () {
      expect(printedPageNumber('first line\nuse a | b | c\nlast line'), isNull);
    });
    test('null when there is no running header or footer', () {
      expect(printedPageNumber('Primary Index as an Indirection\nThere are different opinions'), isNull);
    });
  });

  group('extractPdf', () {
    test('labels use printed page labels when present, else p. N', () async {
      final b = await extractPdf(FakePdfSource([page(900), page(900), page(900)], labels: ['i', 'ii', '1']),
          bookId: 'b', fallbackTitle: 'F');
      expect([for (final u in b.units) u.label], ['p. i', 'p. ii', 'p. 1']);
      final c = await extractPdf(FakePdfSource([page(900), page(900), page(900)]), bookId: 'b', fallbackTitle: 'F');
      expect([for (final u in c.units) u.label], ['p. 1', 'p. 2', 'p. 3']);
    });

    test('a book name that says nothing gives way to the file name', () async {
      for (final (stored, name) in [('DjVu Document', 'My File'), ('img_01', 'My File'), (null, 'My File'), ('Microsoft Word - Core J2EE Patterns.doc', 'Core J2EE Patterns'), ('OAuth 2', 'OAuth 2')]) {
        final b = await extractPdf(FakePdfSource([page(900)], docTitle: stored), bookId: 'b', fallbackTitle: 'My_File');
        expect(b.title, name);
      }
    });

    test('missing printed numbers are filled from neighbours (chapter openings have no footer)', () async {
      final b = await extractPdf(
          FakePdfSource(List.filled(6, page(900)), labels: [null, '12', '13', null, '15', null]),
          bookId: 'b',
          fallbackTitle: 'F');
      expect([for (final u in b.units) u.label], ['p. 11', 'p. 12', 'p. 13', 'p. 14', 'p. 15', 'p. 16']);
    });

    test('books where under half the pages have a printed number use file pages throughout', () async {
      final b = await extractPdf(FakePdfSource(List.filled(4, page(900)), labels: [null, null, null, '7']),
          bookId: 'b', fallbackTitle: 'F');
      expect([for (final u in b.units) u.label], ['p. 1', 'p. 2', 'p. 3', 'p. 4']);
    });

    test('image-only PDF is rejected', () async {
      expect(
        () => extractPdf(FakePdfSource(List.filled(10, page(50))), bookId: 'b', fallbackTitle: 'F'),
        throwsA(isA<ImageOnlyPdfException>().having((e) => e.avgChars, 'avgChars', 50)),
      );
      final ok = await extractPdf(FakePdfSource(List.filled(10, page(900))), bookId: 'b', fallbackTitle: 'F');
      expect(ok.units, hasLength(10));
    });

    test('empty pages are kept as units', () async {
      final b = await extractPdf(FakePdfSource([page(900), '', page(900)]), bookId: 'b', fallbackTitle: 'F');
      expect([for (final u in b.units) u.index], [0, 1, 2]);
      expect(b.units[1].text, '');
    });

    test('units carry their chapter, title falls back to the file name', () async {
      final b = await extractPdf(
          FakePdfSource(List.filled(4, page(900)), outlineEntries: [o('One', 0), o('Two', 2)]),
          bookId: 'b',
          fallbackTitle: 'kafka-guide');
      expect([for (final u in b.units) u.chapter], [0, 0, 1, 1]);
      expect(b.title, 'kafka-guide');
      expect(b.format, 'pdf');
      final t = await extractPdf(FakePdfSource([page(900)], docTitle: 'Kafka: TDG'), bookId: 'b', fallbackTitle: 'x');
      expect(t.title, 'Kafka: TDG');
    });
  });
}
