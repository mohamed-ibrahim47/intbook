import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/figure_match.dart';
import 'package:intbook/import/figure_finder.dart';

import '../support/made_page.dart';

void main() {
  test('a caption starts with its number; a sentence about a figure does not', () {
    expect(captionNumber('Figure 5-3. Leader-based replication'), '5-3');
    expect(captionNumber('Fig. 2.5 Database sizes for the tenants'), '2.5');
    expect(captionNumber('Figure 5–3: The log'), '5-3');
    expect(captionNumber('Figure 7.1'), '7.1');
    expect(captionNumber('Figure 5-3 shows how a write reaches the followers'), isNull);
    expect(captionNumber('as you can see in Figure 5-3.'), isNull);
    expect(captionNumber('figure 3 is not a caption'), isNull);
  });

  test('a figure between a paragraph and its caption', () {
    final p = MadePage()
      ..paragraph(60, 5)
      ..frame(const Box(60, 160, 340, 300))
      ..ink(const Box(100, 190, 180, 230))
      ..line('Leader', 240, left: 200)
      ..line('Figure 5-3. The leader sends its log to', 312)
      ..line('every follower.', 324)
      ..paragraph(360, 6);
    final f = p.found.single;
    expect(f.number, '5-3');
    expect(f.caption, 'Figure 5-3. The leader sends its log to every follower.');
    expect([f.box.left, f.box.top, f.box.right, f.box.bottom], [56, 156, 344, 304]);
  });

  test('the short last line of the paragraph above stays out, even when a link in it is underlined', () {
    final p = MadePage()
      ..paragraph(60, 5)
      ..line('see Figure 5-3.', 130)
      ..ink(const Box(60, 137, 115, 138))
      ..ink(const Box(100, 146, 180, 230))
      ..line('Figure 5-3. The log', 240);
    expect(p.found.single.box.top, greaterThan(139));
  });

  test('two figures on a page keep their own pictures', () {
    final p = MadePage()
      ..ink(const Box(60, 60, 200, 140))
      ..line('Figure 1-1. One', 150)
      ..ink(const Box(60, 200, 300, 280))
      ..line('Figure 1-2. Two', 290);
    expect([for (final f in p.found) (f.number, f.box.top, f.box.bottom)], [('1-1', 56, 144), ('1-2', 196, 284)]);
  });

  test('a caption beside its figure', () {
    final p = MadePage()
      ..paragraph(40, 4)
      ..ink(const Box(40, 120, 220, 330))
      ..line('Figure 7.5 The parts', 200, left: 250)
      ..line('of an API gateway', 212, left: 250)
      ..paragraph(380, 5);
    final f = p.found.single;
    expect(f.box.right, lessThan(250));
    expect([f.box.top, f.box.bottom], [116, 334]);
  });

  test('a caption on top of its figure', () {
    final p = MadePage()
      ..paragraph(40, 4)
      ..line('Figure 5.2. Introduce a token', 130)
      ..ink(const Box(60, 150, 300, 260))
      ..paragraph(300, 5);
    expect([p.found.single.box.top, p.found.single.box.bottom], [146, 264]);
  });

  test('no picture rather than a wrong one', () {
    // Nothing drawn on the page at all.
    expect((MadePage()..paragraph(40, 4)..line('Figure 1-1. Gone', 130)..paragraph(160, 4)).found, isEmpty);
    // The figure was on the page before; the one below has its own caption.
    final other = MadePage()
      ..line('Figure 1-1. Gone', 40)
      ..ink(const Box(60, 70, 300, 200))
      ..line('Figure 1-2. Here', 210);
    expect(other.found.map((f) => f.number), ['1-2']);
    // The drawing goes around the caption, so any straight cut goes through it.
    final around = MadePage()
      ..ink(const Box(40, 60, 360, 200))
      ..line('Figure 1-1. Parts', 210, left: 40)
      ..ink(const Box(200, 200, 360, 330))
      ..ink(const Box(40, 240, 200, 330));
    expect(around.found, isEmpty);
    // A boxed section of the text with a figure in it.
    final boxed = MadePage()
      ..frame(const Box(30, 40, 370, 400))
      ..paragraph(60, 5)
      ..ink(const Box(60, 160, 300, 260))
      ..line('Figure 1-1. Inside', 270);
    expect(boxed.found, isEmpty);
    // A frame with only code in it.
    final listing = MadePage()..frame(const Box(30, 40, 370, 140));
    for (var i = 0; i < 5; i++) {
      listing.line('int x = $i;', 60 + i * 14);
    }
    expect((listing..line('Figure 9-7. The code', 150)).found, isEmpty);
    // A photographed page with a shadow down its side.
    expect((MadePage()..ink(const Box(0, 0, 5, 600))..ink(const Box(60, 160, 300, 260))..line('Figure 1-1. Scan', 270)).found, isEmpty);
  });

  test('a caption broken inside a word keeps the hyphen that belongs to it', () {
    final p = MadePage()
      ..line('Other in-memory maps exist as well.', 60)
      ..ink(const Box(60, 160, 300, 260))
      ..line('Figure 3-1. A log with an in-', 270)
      ..line('memory hash map', 281);
    expect(p.found.single.caption, 'Figure 3-1. A log with an in-memory hash map');
  });
}
