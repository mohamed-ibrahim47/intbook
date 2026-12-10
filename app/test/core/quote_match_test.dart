import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/quote_check.dart';
import 'package:intbook/core/text_unit.dart';

TextUnit u(String text) => TextUnit(bookId: 'b', index: 0, chapter: 0, label: 'p. 1', text: text);
QuoteVerdict check(String quote, String text) => checkQuote(Citation(bookId: 'b', unit: 0, quote: quote), u(text));

void main() {
  test('a compound broken at its own hyphen at a line end matches the clean quote', () {
    expect(check('single-leader replication is common', 'we call it single‐\nleader replication is common'), QuoteVerdict.found);
  });

  test('a code name broken at a line end with no hyphen matches', () {
    expect(check('log.segment.ms controls rolling', 'The setting log.seg\nment.ms controls rolling of segments'),
        QuoteVerdict.found);
  });

  test('the compact fallback still rejects a quote that is not there', () {
    expect(check('multi-leader replication is rare', 'we call it single‐\nleader replication is common'),
        QuoteVerdict.notFound);
  });
}
