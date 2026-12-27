import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/import/epub_extractor.dart';

import '../support/epub_fixture.dart';

void main() {
  test('one unit per heading section', () {
    final b = extractEpub(
        buildEpub(title: 'T', chapters: [('5. Replication', '<h2>Leaders</h2><p>a</p><h2>Followers</h2><p>b</p>')]),
        bookId: 'e');
    expect([for (final u in b.units) u.label], ['§ 5. Replication › Leaders', '§ 5. Replication › Followers']);
    expect([for (final u in b.units) u.text], ['a', 'b']);
    expect([for (final u in b.units) u.chapter], [0, 0]);
  });

  test('chapter without headings is one unit labelled § <chapter title>', () {
    final b = extractEpub(buildEpub(title: 'T', chapters: [('Preface', '<p>Hello</p><p>World</p>')]), bookId: 'e');
    expect(b.units.single.label, '§ Preface');
    expect(b.units.single.text, 'Hello\nWorld');
  });

  test('text before the first heading becomes its own unit labelled § <chapter title>', () {
    final b = extractEpub(
        buildEpub(title: 'T', chapters: [('Ch', '<p>intro</p><h2>Part A</h2><p>body</p>')]), bookId: 'e');
    expect([for (final u in b.units) (u.label, u.text)], [('§ Ch', 'intro'), ('§ Ch › Part A', 'body')]);
  });

  test("the chapter's own title heading does not start a section (real O'Reilly EPUB shape)", () {
    final b = extractEpub(
        buildEpub(title: 'T', chapters: [
          ('5. Replication', '<h1>Chapter 5. Replication</h1><p>intro</p><h1>Leaders</h1><p>x</p><h2>Sync</h2><p>y</p>')
        ]),
        bookId: 'e');
    expect([for (final u in b.units) u.label],
        ['§ 5. Replication', '§ 5. Replication › Leaders', '§ 5. Replication › Sync']);
  });

  test('chapter titles come from toc.ncx too', () {
    final b = extractEpub(buildEpub(title: 'T', useNcx: true, chapters: [('Intro', '<p>a</p>'), ('Next', '<p>b</p>')]),
        bookId: 'e');
    expect([for (final c in b.chapters) c.title], ['Intro', 'Next']);
    expect([for (final c in b.chapters) (c.firstUnit, c.lastUnit)], [(0, 0), (1, 1)]);
  });

  test('a contents entry that says nothing gives way to the heading on the page', () {
    final b = extractEpub(buildEpub(title: 'T', chapters: [('img_01', '<h1>Scaling out</h1><p>a</p>'), ('img_02', '<p>b</p>')]), bookId: 'e');
    expect([for (final c in b.chapters) c.title], ['Scaling out', 'img_02']);
  });

  test('code blocks keep line breaks', () {
    final b = extractEpub(buildEpub(title: 'T', chapters: [('C', '<p>see:</p><pre>a\n  b</pre>')]), bookId: 'e');
    expect(b.units.single.text, contains('a\n  b'));
  });

  test('title comes from the OPF dc:title, text is decoded as UTF-8', () {
    final b = extractEpub(buildEpub(title: 'Software Architecture', chapters: [('C', '<p>O’Reilly “quotes”</p>')]),
        bookId: 'e');
    expect(b.title, 'Software Architecture');
    expect(b.format, 'epub');
    expect(b.units.single.text, 'O’Reilly “quotes”');
  });

  test('chapters with no text (cover image) are skipped', () {
    final b = extractEpub(
        buildEpub(title: 'T', chapters: [('Cover', '<img src="c.jpg"/>'), ('One', '<p>a</p>')]), bookId: 'e');
    expect([for (final c in b.chapters) c.title], ['One']);
    expect(b.chapters.single.index, 0);
    expect(b.units.single.chapter, 0);
  });

  test('not a zip / missing container.xml throws EpubFormatException', () {
    expect(() => extractEpub(Uint8List.fromList(utf8.encode('not a zip')), bookId: 'e'),
        throwsA(isA<EpubFormatException>()));
  });
}
