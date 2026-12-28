import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/figure_match.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/quote_check.dart';
import 'package:intbook/core/text_unit.dart';

TextUnit page(int i, String text) => TextUnit(bookId: 'b', index: i, chapter: 0, label: 'p. ${i + 1}', text: text);

Post post(String quote, {int unit = 5, String title = 'One node takes the writes', String body = 'The leader sends its log.', String? angle, PostKind kind = PostKind.text, List<Slide> slides = const []}) =>
    Post(
        id: 'p', conceptId: 'c', bookId: 'b', kind: kind, language: 'en', source: SourceLabel.book, title: title, body: body, angle: angle, slides: slides,
        citations: [Citation(bookId: 'b', unit: unit, quote: quote)], createdAt: DateTime.utc(2026));

String? pick(Post p, String concept, List<TextUnit> pages) {
  final f = figureFor(p, concept, {for (final u in pages) u.index: u});
  return f == null ? null : '${f.unit}:${f.number}';
}

const quote = 'the leader sends the data change to all of its followers';

void main() {
  test('the figure the book names next to the quote', () {
    final p5 = page(5, 'Replication works as in Figure 5-1: $quote as part of a log.\nFigure 5-1. A setup\nFigure 5-2. Leader and followers');
    expect(pick(post(quote), 'Leader-based replication', [p5]), '5:5-1');
  });

  test('a named figure may stand on the next page or the one before', () {
    final p5 = page(5, 'See Figure 5‐1, where $quote.');
    expect(pick(post(quote), 'X', [p5, page(6, 'Figure 5-1. A setup')]), '6:5-1');
    expect(pick(post(quote), 'X', [page(4, 'Figure 5-1. A setup'), p5]), '4:5-1');
    expect(pick(post(quote), 'X', [p5]), isNull);
  });

  test('some books write "figure 4.14" in their sentences', () {
    expect(pick(post(quote), 'X', [page(5, 'As figure 4.14 shows, $quote.'), page(6, 'Figure 4.14 A setup')]), '6:4.14');
  });

  test('some PDFs end their lines with a carriage return', () {
    expect(pick(post(quote), 'X', [page(5, 'As Figure 5-1 shows,\r$quote.'), page(6, 'Text.\rFigure 5-1. A setup\rMore text.')]), '6:5-1');
  });

  test('a mention some sentences away counts only if the caption is about the same thing', () {
    final away = 'This is another matter. ' * 7;
    expect(pick(post(quote), 'X', [page(5, '$quote. $away See Figure 5-1.\nFigure 5-1. Adding the JAVA_HOME variable')]), isNull);
    expect(pick(post(quote), 'X', [page(5, '$quote. $away See Figure 5-1.\nFigure 5-1. Followers catching up')]), '5:5-1');
  });

  test('without a mention, the caption must be about the idea', () {
    final far = 'word ' * 120;
    final p5 = page(5, '$quote. $far\nFigure 5-3. Leader-based replication with two followers.\n$far');
    expect(pick(post(quote), 'Leader-based replication', [p5]), '5:5-3');
    expect(pick(post('$quote.', title: 'Tombstones', body: 'A deleted key stays for a while.'), 'Tombstone', [page(5, '$quote. $far\nFigure 5-9. The commit hook of a storage engine')]), isNull);
    // One common word is not enough.
    expect(pick(post(quote), 'Leader election', [page(5, '$quote. $far\nFigure 5-9. Leader')]), isNull);
  });

  test('a figure of another page is not taken only for its words', () {
    expect(pick(post(quote), 'Leader-based replication', [page(5, '$quote.'), page(6, 'Figure 5-3. Leader-based replication')]), isNull);
  });

  test('only lessons and examples take a figure', () {
    expect(takesFigure(post(quote)), isTrue);
    expect(takesFigure(post(quote, angle: 'example')), isTrue);
    expect(takesFigure(post(quote, angle: 'pitfall')), isFalse);
    expect(takesFigure(post(quote, angle: 'recall')), isFalse);
    expect(takesFigure(post(quote, kind: PostKind.carousel, slides: const [Slide(caption: 'a'), Slide(caption: 'b')])), isFalse);
  });

  test('a quote is found in the page through line breaks, hyphens and ligatures', () {
    const text = 'Intro. The leader sends the data change to all of its fol‐\nlowers as part of a replication log. The oﬀset is kept.';
    final at = locateQuote(text, 'sends the data change to all of its followers')!;
    expect(text.substring(at.start, at.end), 'sends the data change to all of its fol‐\nlowers');
    final off = locateQuote(text, 'The offset is')!;
    expect(text.substring(off.start, off.end), 'The oﬀset is');
    expect(locateQuote(text, 'the follower sends'), isNull);
    expect(locateQuote(text, ' - '), isNull);
  });
}
