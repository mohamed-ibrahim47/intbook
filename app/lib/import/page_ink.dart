/// A PDF page as the app sees it: where the characters are, and what is drawn. Coordinates are in points from the
/// page's top left corner.
library;

import 'dart:math';
import 'dart:typed_data';

class Box {
  const Box(this.left, this.top, this.right, this.bottom);
  final double left, top, right, bottom;
  double get width => right - left;
  double get height => bottom - top;

  @override
  String toString() => '(${left.round()},${top.round()} ${width.round()}x${height.round()})';
}

class TextLine {
  const TextLine(this.text, this.box, {this.gap = 0, this.even = 0});
  final String text;
  final Box box;

  /// The widest white between two neighbouring characters: the space between two columns of a table.
  final double gap;

  /// The share of neighbouring letters that stand equally far apart: 1 in a typewriter font, about a third in
  /// printed text.
  final double even;
}

double _even(List<double> steps) {
  if (steps.length < 4) return 0;
  final middle = ([...steps]..sort())[steps.length ~/ 2];
  return steps.where((s) => (s - middle).abs() < 0.09 * middle).length / steps.length;
}

/// A page drawn small: BGRA pixels, [scale] pixels to a point.
class PagePicture {
  const PagePicture(this.pixels, this.width, this.height, this.scale);
  final Uint8List pixels;
  final int width, height;
  final double scale;
}

/// The lines of a page: its text split at line breaks, each with the box around its characters.
List<TextLine> linesOf(String text, List<Box> chars) {
  final out = <TextLine>[];
  var start = 0;
  void close(int end) {
    var l = double.infinity, t = double.infinity, r = -double.infinity, b = -double.infinity;
    var gap = 0.0;
    Box? before;
    var beside = false;
    final steps = <double>[];
    for (var i = start; i < end && i < chars.length; i++) {
      if (text[i].trim().isEmpty || chars[i].width <= 0 || chars[i].height <= 0) {
        beside = false;
        continue;
      }
      if (before != null) {
        gap = max(gap, chars[i].left - before.right);
        if (beside) steps.add((chars[i].left + chars[i].right - before.left - before.right) / 2);
      }
      before = chars[i];
      beside = true;
      l = min(l, chars[i].left);
      t = min(t, chars[i].top);
      r = max(r, chars[i].right);
      b = max(b, chars[i].bottom);
    }
    if (r > l) out.add(TextLine(text.substring(start, end).trim(), Box(l, t, r, b), gap: gap, even: _even(steps)));
  }

  for (var i = 0; i < text.length; i++) {
    if (text[i] == '\n' || text[i] == '\r') {
      close(i);
      start = i + 1;
    }
  }
  close(text.length);
  return out;
}

enum Side { none, left, right, both }

/// What is drawn on a page, row by row, with the characters told apart from the rest.
class PageInk {
  PageInk(this.p, List<Box> chars) {
    final n = p.width * p.height;
    final grey = Uint8List(n);
    final count = List<int>.filled(256, 0);
    for (var i = 0; i < n; i++) {
      final o = i * 4;
      final g = (p.pixels[o] + p.pixels[o + 1] * 2 + p.pixels[o + 2]) >> 2;
      grey[i] = g;
      count[g]++;
    }
    var paper = 255;
    for (var g = 0; g < 256; g++) {
      if (count[g] > count[paper]) paper = g;
    }
    _mask = Uint8List(n);
    for (var i = 0; i < n; i++) {
      if ((grey[i] - paper).abs() > 14) _mask[i] = 2;
    }
    for (final c in chars) {
      if (c.width <= 0 || c.height <= 0) continue;
      final x0 = max(0, (c.left * p.scale).floor() - 1), x1 = min(p.width - 1, (c.right * p.scale).ceil() + 1);
      final y0 = max(0, (c.top * p.scale).floor() - 1), y1 = min(p.height - 1, (c.bottom * p.scale).ceil() + 1);
      for (var y = y0; y <= y1; y++) {
        for (var x = x0; x <= x1; x++) {
          if (_mask[y * p.width + x] == 2) _mask[y * p.width + x] = 1;
        }
      }
    }
  }

  final PagePicture p;

  /// 0 paper, 1 text, 2 drawn.
  late final Uint8List _mask;

  /// Straight lines and coloured bands between [top] and [bottom], at least [least] wide. The white between two header
  /// cells doesn't break one.
  List<Box> rules(double top, double bottom, {double least = 70}) {
    final out = <Box>[];
    final skip = max(1, (3 * p.scale).round());
    for (var y = max(0, (top * p.scale).ceil()); y < min(p.height, (bottom * p.scale).floor()); y++) {
      final row = y * p.width;
      int? from;
      var last = 0, drawn = 0, bestFrom = 0, bestTo = -1;
      void close() {
        if (from != null && last - from! > bestTo - bestFrom && drawn > 0.6 * (last - from!)) {
          bestFrom = from!;
          bestTo = last;
        }
        from = null;
        drawn = 0;
      }

      for (var x = 0; x < p.width; x++) {
        final m = _mask[row + x];
        if (m == 0) {
          if (from != null && x - last > skip) close();
          continue;
        }
        from ??= x;
        last = x;
        if (m == 2) drawn++;
      }
      close();
      if (bestTo - bestFrom < least * p.scale) continue;
      final b = Box(bestFrom / p.scale, y / p.scale, (bestTo + 1) / p.scale, (y + 1) / p.scale);
      final before = out.lastOrNull;
      if (before != null && b.top - before.bottom < 1.5 / p.scale && (b.left - before.left).abs() < 4 && (b.right - before.right).abs() < 4) {
        out.last = Box(before.left, before.top, before.right, b.bottom);
      } else {
        out.add(b);
      }
    }
    return out;
  }

  bool _side(double at, int from, int to) {
    final x0 = (at * p.scale).round();
    for (var x = max(0, x0 - 2); x <= min(p.width - 1, x0 + 1); x++) {
      if ([for (var k = from; k < to; k++) k].every((k) => k >= 0 && k < p.height && _mask[k * p.width + x] != 0)) return true;
    }
    return false;
  }

  int get _some => (6 * p.scale).round();

  /// Whether lines go down from [y] at [left] and [right]: a box, or a table that isn't finished.
  bool sidesUnder(double y, double left, double right) {
    final from = (y * p.scale).round() + 1;
    return _side(left, from, from + _some) && _side(right, from, from + _some);
  }

  /// Whether [rule] is the top of a box: its sides go down from it, not up.
  bool opensBox(Box rule) {
    final y = (rule.top * p.scale).round();
    return sidesUnder(rule.top, rule.left, rule.right) && !_side(rule.left, y - _some, y - 1) && !_side(rule.right, y - _some, y - 1);
  }

  /// How wide the ink between [top] and [bottom] is, starting from [left] and [right]. Null if it goes on for more
  /// than a little: a neighbour stands there.
  ({double left, double right})? width(double top, double bottom, double left, double right) {
    bool any(int x) {
      if (x < 0 || x >= p.width) return false;
      for (var y = max(0, (top * p.scale).ceil()); y < min(p.height, (bottom * p.scale).floor()); y++) {
        if (_mask[y * p.width + x] != 0) return true;
      }
      return false;
    }

    var l = (left * p.scale).floor(), r = (right * p.scale).ceil();
    final most = (12 * p.scale).round();
    for (var n = 0; any(l - 1) || any(l - 2); n++, l--) {
      if (n > most) return null;
    }
    for (var n = 0; any(r) || any(r + 1); n++, r++) {
      if (n > most) return null;
    }
    return (left: l / p.scale, right: r / p.scale);
  }

  /// A photographed page has a shadow or a black band down its side; nothing on it can be told apart.
  bool get scanned {
    for (final x0 in [0, p.width - (6 * p.scale).round()]) {
      var rows = 0;
      for (var y = 0; y < p.height; y++) {
        for (var x = x0; x < x0 + 6 * p.scale && x < p.width; x++) {
          if (_mask[y * p.width + x] == 0) continue;
          rows++;
          break;
        }
      }
      if (rows > p.height * 0.25) return true;
    }
    return false;
  }

  /// Whether something is drawn on the rows of [line]: an axis, a frame, an arrow. A paragraph has at most the
  /// underline of a link.
  bool drawnBeside(Box line) {
    final y0 = max(0, (line.top * p.scale).ceil()), y1 = min(p.height, (line.bottom * p.scale).floor());
    var rows = 0;
    for (var y = y0; y < y1; y++) {
      for (var x = 0; x < p.width; x++) {
        if (_mask[y * p.width + x] != 2) continue;
        rows++;
        break;
      }
    }
    return rows > 0.4 * (y1 - y0);
  }

  int _drawn(double top, double bottom, double left, double right) {
    var n = 0;
    for (var y = max(0, (top * p.scale).ceil()); y < min(p.height, (bottom * p.scale).floor()); y++) {
      for (var x = max(0, (left * p.scale).ceil()); x < min(p.width, (right * p.scale).floor()); x++) {
        if (_mask[y * p.width + x] == 2) n++;
      }
    }
    return n;
  }

  /// On which side of a caption the drawing goes on. A frame around figure and caption is on neither.
  Side sideOf(Box cap) {
    final need = 0.7 * cap.height * p.scale;
    final l = _drawn(cap.top, cap.bottom, 0, cap.left), r = _drawn(cap.top, cap.bottom, cap.right, p.width / p.scale);
    if (l > need && r > need) return (l - r).abs() < 0.35 * max(l, r) && max(l, r) < 3.2 * cap.height * p.scale ? Side.none : Side.both;
    return l > need ? Side.left : (r > need ? Side.right : Side.none);
  }

  /// Where a frame starts whose first rows hold only text: that text is the end of the paragraph above it.
  int _frameTop(int from, int left, int right) {
    for (var y = from; y < min(p.height, from + 40 * p.scale); y++) {
      var drawn = 0;
      for (var x = left; x <= right; x++) {
        if (_mask[y * p.width + x] == 2) drawn++;
      }
      if (drawn > 0.9 * (right - left)) return y;
      if (drawn > 0) return from;
    }
    return from;
  }

  /// The box from the first drawn block under [top] to the last ink above [bottom], between [from] and [to].
  /// With [mustReach], blocks end where the paper starts again below that height. With [below], what follows the
  /// last drawn block is left out too. Null if the edge would run through something, or if it is only text.
  Box? figureIn(double top, double bottom, double from, double to, {double? mustReach, bool below = false}) {
    final x0 = max(0, (from * p.scale).ceil()), x1 = min(p.width, (to * p.scale).floor());
    final y0 = max(0, (top * p.scale).ceil()), y1 = min(p.height - 1, (bottom * p.scale).floor());
    if (y1 - y0 < 8) return null;
    final gap = (7 * p.scale).round();
    // Blocks of rows with ink, split at bands of paper.
    final blocks = <({int from, int to, int drawn, int left, int right})>[];
    int? first;
    var lastInk = 0, drawn = 0, left = p.width, right = -1;
    void close() {
      if (first == null) return;
      blocks.add((from: first!, to: lastInk, drawn: drawn, left: left, right: right));
      first = null;
      drawn = 0;
      left = p.width;
      right = -1;
    }

    for (var y = y0; y <= y1; y++) {
      var any = false;
      final row = y * p.width;
      for (var x = x0; x < x1; x++) {
        final m = _mask[row + x];
        if (m == 0) continue;
        any = true;
        if (m == 2) {
          drawn++;
          if (x < left) left = x;
          if (x > right) right = x;
        }
      }
      if (any) {
        if (first != null && y - lastInk > gap) {
          close();
          if (mustReach != null && lastInk > mustReach * p.scale) break;
        }
        first ??= y;
        lastInk = y;
      }
    }
    close();
    bool graphic(({int from, int to, int drawn, int left, int right}) b) => (b.to - b.from) > 10 * p.scale && (b.right - b.left) > 20 * p.scale && b.drawn > 40 * p.scale;
    final start = blocks.indexWhere(graphic);
    if (start < 0) return null;
    final f = _frameTop(blocks[start].from, blocks[start].left, blocks[start].right), t = below ? blocks.lastWhere(graphic).to : blocks.last.to;
    var l = p.width, r = -1;
    for (var y = f; y <= t; y++) {
      for (var x = x0; x < x1; x++) {
        if (_mask[y * p.width + x] == 0) continue;
        if (x < l) l = x;
        if (x > r) r = x;
      }
    }
    int at(int x, int y) => x < 0 || y < 0 || x >= p.width || y >= p.height ? 0 : _mask[y * p.width + x];
    var over = 0, under = 0, side = 0;
    for (var x = l; x <= r; x++) {
      if (f <= y0 + 1 && at(x, y0) == 2 && at(x, y0 - 1) == 2) over++;
      if (t >= y1 - 1 && at(x, y1) == 2 && at(x, y1 + 1) == 2) under++;
    }
    for (var y = f; y <= t; y++) {
      if (from > 0 && at(x0, y) != 0 && at(x0 - 1, y) != 0) side++;
      if (x1 < p.width && at(x1 - 1, y) != 0 && at(x1, y) != 0) side++;
    }
    // Only the two sides of a frame around figure and caption may go on below.
    if (over > 0 || side > 0 || under > 6 * p.scale) return null;
    // A frame with nothing but text in it is a listing, not a picture.
    const inset = 7.0;
    final inside = _drawn(f / p.scale + inset, t / p.scale - inset, l / p.scale + inset, r / p.scale - inset);
    if (inside < max(60 * p.scale, 0.002 * (r - l) * (t - f))) return null;
    return Box(l / p.scale, f / p.scale, (r + 1) / p.scale, (t + 1) / p.scale);
  }
}
