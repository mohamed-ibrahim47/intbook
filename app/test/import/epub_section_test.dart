import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/import/epub_extractor.dart';
import 'package:intbook/import/figure_cutter.dart';

import '../support/epub_fixture.dart';

void main() {
  final bytes = buildEpub(title: 'Hard Parts', images: {
    'img/a.png': [1, 2, 3],
    'img/b.png': [4, 5]
  }, chapters: [
    ('Cover', '<img src="../img/a.png"/>'), // no text: not a unit
    (
      'Coupling',
      '<h1>Coupling</h1><p>Before.</p><h2>Quanta</h2><p>Two services.</p>'
          '<figure><img src="../img/a.png" alt="x"/><h6>Figure 2-1. Two quanta</h6></figure><p>After it.</p>'
          '<h2>Contracts</h2><p>Figure 2-2: Strict and loose</p><svg><image xlink:href="../img/b.png"/></svg><p>End.</p>'
    ),
  ]);

  test('asking for pictures changes neither the sections nor their text', () {
    final book = extractEpub(bytes, bookId: 'b');
    expect(book.units.map((u) => u.label), ['§ Coupling', '§ Coupling › Quanta', '§ Coupling › Contracts']);
    expect(book.units[1].text, isNot(contains('\u0001')));
    for (final u in book.units) {
      final text = epubSection(bytes, u.index).map((p) => p.text).join(' ');
      String flat(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
      expect(flat(text), flat(u.text));
    }
  });

  test('a section with its picture in place', () {
    final parts = epubSection(bytes, 1);
    expect([for (final p in parts) p.image ?? p.text.split('\n').first], ['Two services.', [1, 2, 3], 'Figure 2-1. Two quanta']);
    expect(epubSection(bytes, 9), isEmpty);
  });

  test('the picture that belongs to a caption, under it or above it', () {
    expect(epubFigure(epubSection(bytes, 1), '2-1')?.caption, 'Figure 2-1. Two quanta');
    expect(epubFigure(epubSection(bytes, 2), '2-2')?.image, [4, 5]);
    expect(epubFigure(epubSection(bytes, 1), '2-2'), isNull);
  });
}
