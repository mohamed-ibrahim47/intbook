/// Finds the tables and the code of a PDF page under their captions. Like a figure, one whose end is unclear is
/// left out.
library;

import 'dart:math';

import '../core/book_pictures.dart';
import 'figure_finder.dart';
import 'page_ink.dart';

export 'figure_finder.dart' show FoundFigure;

const _pad = 4.0;

/// Lines side by side: one row of the page.
class _Row {
  _Row(this.lines);
  final List<TextLine> lines;
  double get top => lines.map((l) => l.box.top).reduce(min);
  double get bottom => lines.map((l) => l.box.bottom).reduce(max);
  double get left => lines.map((l) => l.box.left).reduce(min);
  double get right => lines.map((l) => l.box.right).reduce(max);

  /// The widest white in it.
  double get gap {
    final all = [...lines]..sort((a, b) => a.box.left.compareTo(b.box.left));
    var g = all.first.gap;
    for (var i = 1; i < all.length; i++) {
      g = [g, all[i].gap, all[i].box.left - all[i - 1].box.right].reduce(max);
    }
    return g;
  }
}

List<_Row> _rows(Iterable<TextLine> lines) {
  final out = <_Row>[];
  for (final l in [...lines]..sort((a, b) => (a.box.top + a.box.bottom).compareTo(b.box.top + b.box.bottom))) {
    final last = out.lastOrNull;
    final middle = (l.box.top + l.box.bottom) / 2;
    if (last != null && middle < last.lines.last.box.bottom && middle > last.lines.last.box.top) {
      last.lines.add(l);
    } else {
      out.add(_Row([l]));
    }
  }
  return out;
}

/// Below this part of the page only the page number stands: what reaches it goes on over the page.
const _pageEnd = 0.86;

/// What the two finders share: the page's lines, its captions of one type, and the usual sizes.
class _Page {
  _Page(String text, List<Box> chars, this.picture) : lines = linesOf(text, chars) {
    final widths = [for (final l in lines) l.box.width]..sort();
    column = widths.isEmpty ? 0 : max(widths[(widths.length * 0.9).floor().clamp(0, widths.length - 1)], width * 0.45);
    final heights = [for (final l in lines) if (l.box.width > column * 0.6) l.box.height]..sort();
    lineHeight = heights.isEmpty ? 10 : heights[heights.length ~/ 2];
  }
  final PagePicture picture;
  final List<TextLine> lines;
  late final double column, lineHeight;
  double get width => picture.width / picture.scale;
  double get height => picture.height / picture.scale;

  /// The captions of [type], each with its box and the height where the next caption, or the page, ends the search.
  Iterable<({int line, Box box, double limit})> captions(PictureType type) sync* {
    for (final (i, l) in lines.indexed) {
      final c = captionOf(l.text);
      if (c?.type != type) continue;
      final box = captionBox(lines, i, lineHeight);
      var limit = height * 0.96;
      for (final (k, o) in lines.indexed) {
        if (k != i && o.box.top > box.bottom && o.box.top < limit && captionOf(o.text) != null) limit = o.box.top;
      }
      yield (line: i, box: box, limit: limit);
    }
  }

  /// A little white under [bottom], but nothing of the next line.
  double under(double bottom, [Box? other]) => [
        bottom + _pad,
        for (final b in [for (final l in lines) l.box, ?other])
          if (b.top >= bottom - 1) max(bottom, b.top - 1),
      ].reduce(min);

  FoundFigure found(PictureType type, int line, Box box) =>
      FoundFigure(type: type, number: captionOf(lines[line].text)!.number, caption: captionText(lines, line, lineHeight), box: box);
}

/// Tables: from under the caption to the last line (or coloured band) as wide as the first one.
List<FoundFigure> findTables({required String text, required List<Box> chars, required PagePicture picture}) {
  final page = _Page(text, chars, picture);
  final captions = [...page.captions(PictureType.table)];
  if (captions.isEmpty) return const [];
  final ink = PageInk(picture, chars);
  if (ink.scanned) return const [];
  final h = page.lineHeight;
  bool paragraph(_Row r) => r.lines.length == 1 && r.right - r.left > page.column * 0.85 && r.gap < h * 0.8 && r.lines.first.text.split(' ').length >= 6;
  bool cells(_Row r) => r.gap >= h * 0.8;

  final out = <FoundFigure>[];
  for (final c in captions) {
    var rows = _rows(page.lines.where((l) => l.box.top >= c.box.bottom - 1 && l.box.bottom <= c.limit));
    var rules = ink.rules(c.box.bottom, c.limit);
    final first = rules.firstOrNull;
    if (first == null || first.top - c.box.bottom > h * 5 || first.right < c.box.left || first.left > c.box.right) continue;
    if (rows.any((r) => r.bottom <= first.top && !cells(r))) continue; // something else stands in between
    // A box with something else in it, right under the table. A coloured row has cells in it.
    final other = rules.skip(1).where((r) => ink.opensBox(r) && !rows.any((x) => x.top > r.top - 2 && x.top < r.top + h && cells(x))).firstOrNull;
    if (other != null) {
      rows = rows.where((r) => r.bottom <= other.top + 1).toList();
      rules = rules.where((r) => r.top < other.top).toList();
    }
    final same = [for (final r in rules) if ((r.left - first.left).abs() < 6 && (r.right - first.right).abs() < 6) r];
    double? bottom;
    var filled = 0;
    for (var i = 0; i + 1 < same.length; i++) {
      final between = rows.where((r) => (r.top + r.bottom) / 2 > same[i].bottom - 1 && (r.top + r.bottom) / 2 < same[i + 1].top + 1).toList();
      if (between.any(paragraph)) break;
      final several = between.where(cells).length;
      filled += several;
      if (several > 0 || same[i + 1].top - same[i].bottom < h * 0.8) bottom = same[i + 1].bottom;
    }
    if (filled < 2 && !(filled == 1 && rows.any((r) => r.bottom <= first.top + 2))) bottom = null;
    if (bottom != null) {
      // More cells right under the last line: the table goes on without lines.
      final next = rows.where((r) => r.top > bottom! - 1).firstOrNull;
      if (next != null && cells(next) && next.top - bottom < h * 1.2 && next.left >= first.left - 3 && next.right <= first.right + 3) bottom = null;
    }
    // Only the header has a line: the table ends where the text goes on at the left edge, after some white.
    if (bottom == null) {
      final under = rows.where((r) => r.top > first.bottom - 3).toList();
      var several = 0;
      _Row? last;
      for (final r in under) {
        final goesOn = cells(r) || r.left > first.left + h * 2;
        if (goesOn && (last == null || r.top - last.bottom < h * 2)) {
          if (cells(r)) several++;
          last = r;
          continue;
        }
        if (last != null && several >= 2 && r.top - last.bottom > h * 0.7) bottom = last.bottom;
        last = null;
        break;
      }
      if (other != null && last != null && several >= 2) bottom = last.bottom;
    }
    if (bottom == null) continue;
    final end = bottom;
    // The last thing on its page: the rest may stand on the next one.
    if (end > page.height * _pageEnd || (end > page.height * 0.75 && !page.lines.any((l) => l.box.top > end + 2 && l.box.bottom < page.height * 0.93))) continue;
    if (other == null && ink.sidesUnder(end, first.left, first.right)) continue;
    final top = [first.top, for (final r in rows) if (r.bottom <= first.top + 2) r.top].reduce(min);
    final edge = ink.width(top, end, first.left, first.right);
    if (edge == null) continue;
    final box = Box(max(0, edge.left - _pad), max(c.box.bottom + 1.5, top - _pad), min(page.width, edge.right + _pad), page.under(end, other));
    if (box.width < 70 || box.height < 24) continue;
    out.add(page.found(PictureType.table, c.line, box));
  }
  return out;
}

/// Code: the lines in a typewriter font under the caption, up to the text that goes on after them.
List<FoundFigure> findListings({required String text, required List<Box> chars, required PagePicture picture}) {
  final page = _Page(text, chars, picture);
  final captions = [...page.captions(PictureType.code)];
  if (captions.isEmpty) return const [];
  final ink = PageInk(picture, chars);
  if (ink.scanned) return const [];
  final h = page.lineHeight;
  final out = <FoundFigure>[];
  for (final c in captions) {
    final rows = _rows(page.lines.where((l) => l.box.top >= c.box.bottom - 1 && l.box.bottom <= c.limit));
    final code = <_Row>[];
    _Row? after;
    for (final r in rows) {
      final l = r.lines.first;
      // "}" and "else" are too short to tell; they belong to the code around them.
      final short = l.text.replaceAll(' ', '').length < 6;
      if (r.lines.every((l) => l.even >= 0.8) || (short && code.isNotEmpty && r.top - code.last.bottom < h * 3 && r.lines.length == 1 && r.top < page.height * 0.92)) {
        code.add(r);
      } else {
        after = r;
        break;
      }
    }
    while (code.isNotEmpty && code.last.top - (code.length > 1 ? code[code.length - 2].bottom : c.box.bottom) > h * 3) {
      after = code.removeLast();
    }
    if (code.length < 3 || code.first.top - c.box.bottom > h * 3) continue;
    if (after == null || code.last.bottom > page.height * _pageEnd) continue; // it goes on over the page
    // Something right under it: notes that belong to the code, or more code in a mix of letters.
    if (after.top - code.last.bottom < h * 0.5 || after.lines.any((l) => l.even > 0.6)) continue;
    final all = code.expand((r) => r.lines).map((l) => l.text.trim()).join('\n');
    int count(String s) => s.allMatches(all).length;
    if (count('{') != count('}') || count('(') != count(')') || all.endsWith(',')) continue;
    final left = code.map((r) => r.left).reduce(min), right = code.map((r) => r.right).reduce(max);
    final edge = ink.width(code.first.top, code.last.bottom, left, right);
    if (edge == null) continue;
    out.add(page.found(PictureType.code, c.line,
        Box(max(0, edge.left - _pad), max(c.box.bottom + 1.5, code.first.top - _pad), min(page.width, edge.right + _pad), page.under(code.last.bottom))));
  }
  return out;
}
