import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/quote_check.dart';
import 'package:intbook/core/text_unit.dart';

TextUnit unit(int i, String text) => TextUnit(bookId: 'k', index: i, chapter: 0, label: 'p. $i', text: text);
Citation cite(int i, String quote) => Citation(bookId: 'k', unit: i, quote: quote);

void main() {
  final p112 = unit(112, 'Followers attempt to stay up-to-date. The leader waits for all in-sync repli-\ncas '
      'before it answers, and then the leader drops the');
  final p113 = unit(113, 'follower from the ISR when it lags for longer than replica.lag.time.max.ms.');

  test('exact quote is found', () {
    expect(checkQuote(cite(112, 'Followers attempt to stay up-to-date'), p112), QuoteVerdict.found);
  });

  test('quote with different whitespace and a hyphen break is found', () {
    expect(checkQuote(cite(112, 'waits for all  in-sync replicas'), p112), QuoteVerdict.found);
  });

  test('quote spanning into the next unit is found', () {
    expect(checkQuote(cite(112, 'the leader drops the follower from the ISR'), p112, next: p113), QuoteVerdict.found);
  });

  test('quote not in the text is notFound', () {
    expect(checkQuote(cite(112, 'the controller elects a new leader'), p112, next: p113), QuoteVerdict.notFound);
  });

  test('11-character quote is tooShort', () {
    expect(checkQuote(cite(112, 'the leader '), p112), QuoteVerdict.tooShort);
    expect(checkQuote(cite(112, 'the leaderx'), p112), QuoteVerdict.tooShort);
  });

  test('12-character quote is long enough', () {
    expect(checkQuote(cite(112, 'Followers at'), p112), QuoteVerdict.found);
  });

  test('null unit is unknownUnit', () {
    expect(checkQuote(cite(999, 'Followers attempt to stay up-to-date'), null), QuoteVerdict.unknownUnit);
  });

  group('allQuotesFound', () {
    final byIndex = {112: p112, 113: p113};
    TextUnit? lookup(String bookId, int index) => bookId == 'k' ? byIndex[index] : null;

    test('true when every citation is found, looking up the next unit', () {
      expect(
          allQuotesFound([
            cite(112, 'Followers attempt to stay up-to-date'),
            cite(112, 'the leader drops the follower from the ISR'),
          ], lookup),
          isTrue);
    });

    test('false when any one citation fails', () {
      expect(
          allQuotesFound([
            cite(112, 'Followers attempt to stay up-to-date'),
            cite(113, 'something the book never says'),
          ], lookup),
          isFalse);
    });

    test('false for an empty list (a post must cite something)', () {
      expect(allQuotesFound(const [], lookup), isFalse);
    });
  });
}
