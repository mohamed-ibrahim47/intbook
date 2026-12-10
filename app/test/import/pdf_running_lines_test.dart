import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/quote_check.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/import/pdf_extractor.dart';

import '../support/fake_pdf_source.dart';

void main() {
  // Pages shaped like the real O'Reilly PDFs: the running footer/header is a line of the page text.
  final pages = [
    '${'x' * 300}\nIn the 1970s the network model and the hierarchical model\n28 | Chapter 2: Data Models and Query Languages',
    'were the main alternatives, but the relational model came to dominate them.\n${'y' * 300}\nReplication | 29',
    '30 | Chapter 5: Replication\nEvery write is applied by the leader; this is called repli‐',
    'cation of the log, and followers apply it in order.\n${'z' * 300}\nReplication | 31',
  ];

  test('running footer/header lines are dropped from unit text, labels still come from them', () async {
    final b = await extractPdf(FakePdfSource(pages, labels: ['28', '29', '30', '31']), bookId: 'd', fallbackTitle: 'D');
    expect(b.units[0].text, isNot(contains('28 | Chapter 2')));
    expect(b.units[1].text, isNot(contains('Replication | 29')));
    expect(b.units[2].text, isNot(contains('30 | Chapter 5')));
    expect([for (final u in b.units) u.label], ['p. 28', 'p. 29', 'p. 30', 'p. 31']);
    expect(b.units[1].text, startsWith('were the main'));
  });

  test('a quote crossing a real-shaped page break is found', () async {
    final b = await extractPdf(FakePdfSource(pages, labels: ['28', '29', '30', '31']), bookId: 'd', fallbackTitle: 'D');
    const q = 'the network model and the hierarchical model were the main alternatives';
    expect(checkQuote(const Citation(bookId: 'd', unit: 0, quote: q), b.units[0], next: b.units[1]), QuoteVerdict.found);
  });

  test('a word hyphenated across a page break is rejoined', () async {
    final b = await extractPdf(FakePdfSource(pages, labels: ['28', '29', '30', '31']), bookId: 'd', fallbackTitle: 'D');
    const q = 'this is called replication of the log';
    expect(checkQuote(const Citation(bookId: 'd', unit: 2, quote: q), b.units[2], next: b.units[3]), QuoteVerdict.found);
  });

  test('stripRunningLines keeps a page with no running line unchanged', () {
    expect(stripRunningLines('a | b in the middle\nplain text'), 'a | b in the middle\nplain text');
  });
}
