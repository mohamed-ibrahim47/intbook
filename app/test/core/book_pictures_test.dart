import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/book_pictures.dart';
import 'package:intbook/core/quote_check.dart';
import 'package:intbook/core/text_unit.dart';

TextUnit page(int i, String text) => TextUnit(bookId: 'b', index: i, chapter: 0, label: 'p. ${i + 1}', text: text);

void main() {
  group('captions', () {
    (PictureType, String, String)? read(String line) {
      final c = captionOf(line);
      return c == null ? null : (c.type, c.number, c.title);
    }

    test('figures, tables and code, in the ways publishers write them', () {
      expect(read('Figure 5-3. Leader-based replication'), (PictureType.figure, '5-3', 'Leader-based replication'));
      expect(read('Figure 5.18 sum.h header.'), isNull); // no capital: it could be a sentence
      expect(read('Fig. 2.6 The Rock cluster architecture'), (PictureType.figure, '2.6', 'The Rock cluster architecture'));
      expect(read('Table 4‐6: An example of Simpson’s paradox.a'), (PictureType.table, '4-6', 'An example of Simpson’s paradox'));
      expect(read('Table A-8. Flags for memory management'), (PictureType.table, 'A-8', 'Flags for memory management'));
      expect(read('Example 2-7. A more concise way'), (PictureType.code, '2-7', 'A more concise way'));
      expect(read('Listing 6.5 An event handler'), (PictureType.code, '6.5', 'An event handler'));
      expect(read('Figure 9-10.'), (PictureType.figure, '9-10', ''));
    });

    test('sentences, contents pages and code are not captions', () {
      for (final l in [
        'Table 4-1 summarizes the various RAID configurations.',
        'Figure 4-10, you can see a compressed page',
        'TABLE OF CONTENT',
        'TableInfo ti = new TableInfo();',
        'Table Split Technique 254',
        'Example 145',
        'Example 3: a request',
        'Table 3.5 Coefficients for Eq. (3.6) with writes ............... 32',
        'Table 15-4, “Trade-offs between point-to-point”',
      ]) {
        expect(read(l), isNull, reason: l);
      }
    });
  });

  test('the pictures of a page: one each, with a title that runs over two lines', () {
    final found = picturesOn(page(7, 'As Figure 5-1 shows, it works.\nFigure 5-1.\nFigure 5-1. One leader and\ntwo followers.\nMore text.\nTable 5-2. Settings\nName Value'));
    expect([for (final f in found) '${f.unit} ${f.type.name} ${f.number} ${f.title}'], ['7 figure 5-1 One leader and two followers', '7 table 5-2 Settings']);
  });

  test('the next heading is not part of a caption', () {
    String title(String text) => picturesOn(TextUnit(bookId: 'k', index: 1, chapter: 0, label: 'p. 2', text: text)).single.title;
    const full = 'The scope of a test grows with every service that talks to another one, so the tests get slower and slower.';
    expect(title('Figure 3-7. Testing scope is increased as services communicate with one another\nDeployability\n$full'), 'Testing scope is increased as services communicate with one another');
    expect(title('Figure 3-7. Testing scope is increased as services communicate with the topics in\nApache Kafka\n$full'), endsWith('with the topics in Apache Kafka'));
  });

  test('a caption ends where its line ends early, and may start under its number', () {
    const body = 'Assume that an algorithmic improvement is made to the business part of the program';
    expect(picturesOn(page(1, '$body\nFigure 2-1. Typical program flow\n$body')).single.title, 'Typical program flow');
    expect(picturesOn(page(1, 'Figure 16.7\nSome blocks of an ordered\nfile of records.\n$body')).single.title, 'Some blocks of an ordered file of records');
  });

  group('what the book says about a picture', () {
    const long = 'Every write goes to the leader first, and the leader sends it on to all of its followers as\n'
        'part of a log. In Figure 5-1, user 1234 updates a picture, and the update goes to the leader\n'
        'first. Shortly afterward, the leader sends the change to its followers. Each of them applies\n'
        'the writes in the order in which they were processed on the leader, which keeps them equal.\n';
    const picture = BookPicture(unit: 5, type: PictureType.figure, number: '5-1', title: 'One leader');

    test('the sentence that names it and what follows, word for word', () {
      final about = aboutPicture(picture, {5: page(5, '${long}Figure 5-1. One leader\nDeleted Events\nA deleted key stays for a while.')})!;
      expect(about.unit, 5);
      expect(about.sentences.first, 'In Figure 5-1, user 1234 updates a picture, and the update goes to the leader first.');
      expect(about.sentences[1], 'Shortly afterward, the leader sends the change to its followers.');
      expect(checkQuote(Citation(bookId: 'b', unit: 5, quote: about.sentences.join(' ')), page(5, long)), QuoteVerdict.found);
    });

    test('it may stand on the page before or after', () {
      expect(aboutPicture(picture, {4: page(4, long), 5: page(5, 'Figure 5-1. One leader')})!.unit, 4);
      expect(aboutPicture(picture, {5: page(5, 'Figure 5-1. One leader'), 6: page(6, long)})!.unit, 6);
    });

    test('headings, half sentences and other pictures do not get in', () {
      final text = 'which keeps the copies equal, as Figure 5-1 shows.\nReading Your Own Writes\n'
          'Many applications let the user send some data and then look at what they have sent, as in Figure 5-1.\nFigure 5-1. One leader';
      expect(aboutPicture(picture, {5: page(5, text)})!.sentences, ['Many applications let the user send some data and then look at what they have sent, as in Figure 5-1.']);
      expect(aboutPicture(picture, {5: page(5, 'See Figure 5-12 for the whole story, which is long and hard.\nFigure 5-1. One leader')}), isNull);
    });

    test('words broken at a line end keep a hyphen that belongs to them', () {
      const text = 'Figure 5-1 shows a suite of many multiple\u0002choice problems, each of them with a single right choice.\nThere are multiple ways.';
      final about = aboutPicture(picture, {5: page(5, text)})!;
      expect(about.sentences.first, 'Figure 5-1 shows a suite of many multiple-choice problems, each of them with a single right choice.');
      expect(checkQuote(Citation(bookId: 'b', unit: 5, quote: about.sentences.first), page(5, text)), QuoteVerdict.found);
    });

    test('a footnote or the start of a list does not count', () {
      const text = 'Figure 5-1 shows a schema diagram; it displays the structure of each record type.\n6Schema changes are needed as time goes by and requirements change with it.\n'
          'The levels are shown in Figure 5-1: 1. The first level is the system prompt, and so on.';
      expect(aboutPicture(picture, {5: page(5, text)})!.sentences, ['Figure 5-1 shows a schema diagram; it displays the structure of each record type.']);
    });

    test('words broken at a line end are joined', () {
      final text = 'In Figure 5-1 the leader sends its replica‐\ntion log to every follower, and each of them applies all of the writes.';
      expect(aboutPicture(picture, {5: page(5, text)})!.sentences.single, 'In Figure 5-1 the leader sends its replication log to every follower, and each of them applies all of the writes.');
    });
  });
}
