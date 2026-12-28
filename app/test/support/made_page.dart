import 'dart:typed_data';

import 'package:intbook/import/figure_finder.dart';
import 'package:intbook/import/table_finder.dart';

/// A made-up page, 400 x 600 points at one pixel to a point.
class MadePage {
  final _pixels = Uint8List(400 * 600 * 4)..fillRange(0, 400 * 600 * 4, 255);
  final _text = StringBuffer();
  final _chars = <Box>[];

  /// A line of text: each character is a dark box, 5 wide and 9 high.
  void line(String s, double top, {double left = 40, double step = 5}) {
    if (_text.isNotEmpty) {
      _text.write('\n');
      _chars.add(const Box(0, 0, 0, 0));
    }
    for (var i = 0; i < s.length; i++) {
      _text.write(s[i]);
      final b = Box(left + i * step, top, left + i * step + step - 1, top + 9);
      _chars.add(b);
      if (s[i] != ' ') ink(b);
    }
  }

  void ink(Box b) {
    for (var y = b.top.round(); y < b.bottom.round(); y++) {
      for (var x = b.left.round(); x < b.right.round(); x++) {
        _pixels.fillRange((y * 400 + x) * 4, (y * 400 + x) * 4 + 3, 0);
      }
    }
  }

  void frame(Box b) {
    ink(Box(b.left, b.top, b.right, b.top + 1));
    ink(Box(b.left, b.bottom - 1, b.right, b.bottom));
    ink(Box(b.left, b.top, b.left + 1, b.bottom));
    ink(Box(b.right - 1, b.top, b.right, b.bottom));
  }

  void paragraph(double top, int lines) {
    for (var i = 0; i < lines; i++) {
      line('the log is read by every follower in the order it was written', top + i * 14);
    }
  }

  /// A line across the page, like the ones above and below a table.
  void rule(double top, {double left = 40, double right = 340}) => ink(Box(left, top, right, top + 1));

  /// One row of a table: its cells, 100 apart.
  void row(double top, List<String> cells, {double left = 40}) {
    final line = StringBuffer();
    for (final (i, c) in cells.indexed) {
      line.write(i == cells.length - 1 ? c : c.padRight(20));
    }
    this.line('$line', top, left: left);
  }

  /// Letters of different widths, as printed text has them.
  void prose(String s, double top, {double left = 40}) {
    if (_text.isNotEmpty) {
      _text.write('\n');
      _chars.add(const Box(0, 0, 0, 0));
    }
    var x = left;
    for (var i = 0; i < s.length; i++) {
      final w = 'iltfjr.,\''.contains(s[i]) ? 3.0 : ('mwMW'.contains(s[i]) ? 8.0 : 5.0);
      _text.write(s[i]);
      final b = Box(x, top, x + w - 1, top + 9);
      _chars.add(b);
      if (s[i] != ' ') ink(b);
      x += w;
    }
  }

  PagePicture get _picture => PagePicture(_pixels, 400, 600, 1);
  List<FoundFigure> get found => findFigures(text: '$_text', chars: _chars, picture: _picture);
  List<FoundFigure> get tables => findTables(text: '$_text', chars: _chars, picture: _picture);
  List<FoundFigure> get listings => findListings(text: '$_text', chars: _chars, picture: _picture);
}
