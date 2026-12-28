import 'normalize.dart';
import 'text_unit.dart';

enum QuoteVerdict { found, notFound, tooShort, unknownUnit }

/// Quotes shorter than this (after normalising) are too weak to count as grounding.
const minQuoteLength = 12;

/// Checks that a citation's quote really appears in its unit. The quote may run on into
/// the next unit (page breaks), so [next] is searched too.
QuoteVerdict checkQuote(Citation c, TextUnit? unit, {TextUnit? next}) {
  if (unit == null) return QuoteVerdict.unknownUnit;
  final quote = normalizeForMatch(c.quote);
  if (quote.length < minQuoteLength) return QuoteVerdict.tooShort;
  // Joined with a line break so a word hyphenated across the page break is rejoined.
  final raw = next == null ? unit.text : '${unit.text}\n${next.text}';
  if (normalizeForMatch(raw).contains(quote)) return QuoteVerdict.found;
  // Second pass ignores hyphens and spaces: compounds and code names broken at a line end.
  return compactForMatch(raw).contains(compactForMatch(c.quote)) ? QuoteVerdict.found : QuoteVerdict.notFound;
}

/// True when every citation is found. A post with no citations fails: it must cite its book.
bool allQuotesFound(List<Citation> cs, TextUnit? Function(String bookId, int index) lookup) {
  if (cs.isEmpty) return false;
  for (final c in cs) {
    final v = checkQuote(c, lookup(c.bookId, c.unit), next: lookup(c.bookId, c.unit + 1));
    if (v != QuoteVerdict.found) return false;
  }
  return true;
}

/// Where [quote] stands in [text], through line breaks, hyphens and ligatures; null when it doesn't.
({int start, int end})? locateQuote(String text, String quote) {
  final wanted = compactForMatch(quote);
  if (wanted.isEmpty) return null;
  final compact = StringBuffer();
  final from = <int>[]; // for each character of the compact text, its place in [text]
  for (var i = 0; i < text.length; i++) {
    final c = compactForMatch(text[i]);
    compact.write(c);
    for (var k = 0; k < c.length; k++) {
      from.add(i);
    }
  }
  final at = compact.toString().indexOf(wanted);
  return at < 0 ? null : (start: from[at], end: from[at + wanted.length - 1] + 1);
}
