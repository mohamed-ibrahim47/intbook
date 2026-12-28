import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/book_pictures.dart';
import 'package:intbook/import/page_ink.dart';

import '../support/made_page.dart';

void main() {
  group('tables', () {
    test('from under the caption to the last line of the same width', () {
      final p = MadePage()
        ..paragraph(60, 3)
        ..line('Table 5-1. What each setting can lose', 120)
        ..rule(134)
        ..row(140, ['Setting', 'Waits for', 'Can lose'])
        ..rule(154)
        ..row(160, ['acks=0', 'nobody', 'anything'])
        ..row(176, ['acks=1', 'the leader', 'the last writes'])
        ..rule(192)
        ..paragraph(210, 6);
      final t = p.tables.single;
      expect((t.type, t.number, t.caption), (PictureType.table, '5-1', 'Table 5-1. What each setting can lose'));
      expect([t.box.left, t.box.top, t.box.right, t.box.bottom], [36, 130.5, 344, 197]);
    });

    test('the line above the page number is not the end of the table', () {
      final p = MadePage()
        ..line('Table 5-1. Settings', 120)
        ..rule(134)
        ..row(140, ['Setting', 'Waits for'])
        ..row(160, ['acks=0', 'nobody'])
        ..rule(176)
        ..line('See the next chapter.', 200)
        ..rule(560);
      expect(p.tables.single.box.bottom, 181);
    });

    test('a table that runs on to the next page has no last line: no picture', () {
      final p = MadePage()
        ..paragraph(60, 3)
        ..line('Table 5-1. Settings', 120)
        ..rule(134)
        ..row(140, ['Setting', 'Waits for'])
        ..rule(154);
      for (var y = 160.0; y < 590; y += 16) {
        p.row(y, ['acks=0', 'nobody']);
      }
      expect(p.tables, isEmpty);
    });

    test('only the header has a line under it: the table ends where the paragraph starts', () {
      final p = MadePage()
        ..line('Table 5-1. Settings', 120)
        ..row(140, ['Setting', 'Waits for', 'Can lose'])
        ..rule(152)
        ..row(158, ['acks=0', 'nobody', 'anything'])
        ..row(172, ['acks=1', 'the leader', 'the last writes'])
        ..paragraph(200, 6);
      final b = p.tables.single.box;
      expect([b.top, b.bottom], [136, 185]);
    });

    test('a header right under the caption is part of the table, not of the caption', () {
      final p = MadePage()
        ..line('Table 5-1. Stock', 120)
        ..row(132, ['ISBN', 'Stock'])
        ..rule(144)
        ..row(150, ['0001', '10'])
        ..rule(164)
        ..paragraph(190, 4);
      final t = p.tables.single;
      expect((t.caption, t.box.top), ('Table 5-1. Stock', 130.5));
    });

    test('a note close under the last line stays out', () {
      final p = MadePage()
        ..line('Table 5-1. Settings', 120)
        ..rule(134)
        ..row(140, ['Setting', 'Waits for'])
        ..row(156, ['acks=0', 'nobody'])
        ..rule(170)
        ..line('a. These are the defaults.', 173)
        ..paragraph(200, 4);
      expect(p.tables.single.box.bottom, 172);
    });

    test('a header alone, or a table that ends with the page, goes on elsewhere', () {
      final header = MadePage()
        ..line('Table 5-1. Settings', 480)
        ..rule(494)
        ..row(500, ['Setting', 'Waits for'])
        ..rule(514);
      expect(header.tables, isEmpty);
      final p = MadePage()..line('Table 5-1. Settings', 420);
      for (var y = 434.0; y < 540; y += 16) {
        p
          ..rule(y)
          ..row(y + 4, ['acks=0', 'nobody']);
      }
      p.rule(546);
      expect(p.tables, isEmpty);
    });

    test('a box right under a table without a last line stays out', () {
      final p = MadePage()
        ..line('Table 5-1. Settings', 120)
        ..row(140, ['Setting', 'Waits for', 'Can lose'])
        ..rule(152)
        ..row(158, ['acks=0', 'nobody', 'anything'])
        ..row(172, ['acks=1', 'the leader', 'the last writes'])
        ..frame(const Box(40, 186, 340, 260))
        ..line('Oracle', 196, left: 70)
        ..paragraph(300, 6);
      expect(p.tables.single.box.bottom, lessThan(187));
    });

    test('a sentence about a table is no caption', () {
      final p = MadePage()
        ..line('Table 5-1 lists what each setting can lose', 120)
        ..rule(134)
        ..row(140, ['Setting', 'Waits for'])
        ..rule(154);
      expect(p.tables, isEmpty);
    });
  });

  group('code', () {
    test('the lines in equal letters under the caption', () {
      final p = MadePage()
        ..prose('Example 3-2. Sending a record', 100)
        ..line('try (var p = new Producer(props)) {', 120)
        ..line('p.send(record);', 132, left: 50)
        ..line('}', 144)
        ..prose('The producer sends it in the background, and the reply comes later.', 172)
        ..prose('A second line of the same paragraph follows it here on the page.', 186);
      final c = p.listings.single;
      expect((c.type, c.number, c.caption), (PictureType.code, '3-2', 'Example 3-2. Sending a record'));
      expect([c.box.left, c.box.top, c.box.right, c.box.bottom], [36, 116, 218, 157]);
    });

    test('code that is cut by the end of the page: no picture', () {
      final p = MadePage()
        ..prose('Listing 3.2 Sending a record', 500)
        ..line('try (var p = new Producer(props)) {', 520)
        ..line('p.send(record);', 532, left: 50);
      expect(p.listings, isEmpty);
    });

    test('code that stops in the middle: no picture', () {
      final p = MadePage()
        ..prose('Example 3-2. Sending a record', 100)
        ..line('create table t (id int);', 120)
        ..line('select a from t', 132)
        ..line('where a = 1,', 144)
        ..prose('The producer sends it in the background, and the reply comes later.', 172);
      expect(p.listings, isEmpty);
    });

    test('text in printed letters under the caption is not code', () {
      final p = MadePage()
        ..prose('Example 4.1 The interleaving of tenants', 100)
        ..prose('As far as replication is concerned, it is state of the art to mirror.', 114)
        ..prose('The tenants are sorted by load and then assigned one by one.', 128)
        ..prose('The rest is assigned to the second server, and so on, until all fit.', 142);
      expect(p.listings, isEmpty);
    });
  });
}
