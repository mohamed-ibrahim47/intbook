/// Finds the figures of a PDF page from what every PDF gives: where the characters are, and what the page looks
/// like.
library;

import 'dart:math';

import '../core/book_pictures.dart';
import '../core/figure_match.dart' show captionNumber;
import 'page_ink.dart';

export 'page_ink.dart' show Box, PagePicture, TextLine, linesOf;

class FoundFigure {
  const FoundFigure({required this.number, required this.caption, required this.box, this.type = PictureType.figure});
  final PictureType type;

  /// "5-3".
  final String number;

  /// "Figure 5-3. Leader-based replication".
  final String caption;

  /// The picture, without its caption.
  final Box box;
}

const _minWidth = 70.0, _minHeight = 36.0, _pad = 4.0;

/// Every figure with a caption: under it, beside it or, in some books, above it. A figure whose edges are unclear
/// is left out: no picture is better than half of one.
List<FoundFigure> findFigures({required String text, required List<Box> chars, required PagePicture picture}) {
  final lines = linesOf(text, chars);
  final captions = [for (final (i, l) in lines.indexed) if (captionNumber(l.text) != null) i];
  if (captions.isEmpty) return const [];
  final page = PageInk(picture, chars);
  if (page.scanned) return const [];
  final widths = [for (final l in lines) l.box.width]..sort();
  final pageWidth = picture.width / picture.scale, pageHeight = picture.height / picture.scale;
  final column = max(widths[(widths.length * 0.9).floor().clamp(0, widths.length - 1)], pageWidth * 0.45);
  final heights = [for (final l in lines) if (l.box.width > column * 0.6) l.box.height]..sort();
  final lineHeight = heights.isEmpty ? 10.0 : heights[heights.length ~/ 2];
  // The white between two lines of a paragraph.
  final gaps = [
    for (var i = 1; i < lines.length; i++)
      if (lines[i - 1].box.width > column * 0.6 && lines[i].box.top > lines[i - 1].box.top && lines[i].box.top - lines[i - 1].box.bottom < lineHeight * 1.5)
        lines[i].box.top - lines[i - 1].box.bottom
  ]..sort();
  final leading = max(lineHeight * 0.75, gaps.isEmpty ? 0.0 : gaps[gaps.length ~/ 2] + 2);

  final out = <FoundFigure>[];
  for (final c in captions) {
    final cap = captionBox(lines, c, lineHeight);
    bool stops(TextLine l) => (_isBody(l, column, lineHeight) && !page.drawnBeside(l.box)) || captionNumber(l.text) != null;
    // Paragraph text above the caption ends the search.
    final above = [for (final (i, l) in lines.indexed) if (i != c && l.box.bottom <= cap.top + 2) l]..sort((a, b) => b.box.bottom.compareTo(a.box.bottom));
    var limit = above.where(stops).firstOrNull?.box.bottom ?? 0.0;
    // The short last line of that paragraph.
    for (var again = limit > 0; again;) {
      again = false;
      for (final l in above) {
        if (l.box.top >= limit - 1 && l.box.top - limit < leading && l.box.bottom < cap.top - lineHeight && !page.drawnBeside(l.box)) {
          limit = l.box.bottom;
          again = true;
        }
      }
    }
    var from = 0.0, to = pageWidth, low = cap.top;
    // The drawing goes on next to the caption: the caption stands beside the figure, not under it.
    final beside = page.sideOf(cap);
    if (beside == Side.both) continue;
    if (beside != Side.none) {
      beside == Side.right ? from = cap.right + 1 : to = cap.left - 1;
      final below = [for (final l in lines) if (l.box.top > cap.top && stops(l)) l.box.top];
      low = below.isEmpty ? pageHeight * 0.95 : below.reduce(min);
    }
    var box = page.figureIn(limit + 1, low - 1.5, from, to, mustReach: beside == Side.none ? null : cap.top);
    if (box == null && beside == Side.none) {
      // Some books put the caption on top. The figure below must not have a caption of its own.
      final next = ([for (final l in lines) if (l.box.top > cap.bottom && stops(l)) l]..sort((a, b) => a.box.top.compareTo(b.box.top))).firstOrNull;
      if (next != null && captionNumber(next.text) != null) continue;
      limit = cap.bottom;
      low = next?.box.top ?? pageHeight * 0.95;
      box = page.figureIn(limit + 1.5, low - 1.5, from, to, below: true);
      if (box != null && box.top - cap.bottom > 40) continue;
    }
    if (box == null || box.width < _minWidth || box.height < _minHeight) continue;
    if (box.width * box.height > 0.92 * pageWidth * pageHeight) continue;
    // Sentences inside: a boxed section of the text that has the figure somewhere in it.
    final b = box;
    if (lines.where((l) => l.box.top > b.top && l.box.bottom < b.bottom && l.box.width > column * 0.7 && _isBody(l, column, lineHeight)).length >= 2) continue;
    out.add(FoundFigure(
        number: captionNumber(lines[c].text)!,
        caption: captionText(lines, c, lineHeight),
        box: Box(max(from, box.left - _pad), max(limit + 1.5, box.top - _pad), min(to, box.right + _pad), min(low - 1.5, box.bottom + _pad))));
  }
  return out;
}

bool _isBody(TextLine l, double column, double lineHeight) {
  final words = l.text.split(' ').length;
  return l.box.height < lineHeight * 1.6 && (l.box.width > column * 0.62 && words >= 6 || l.box.width > column * 0.4 && words >= 9);
}

/// The lines of the caption that starts at [c].
List<TextLine> _captionLines(List<TextLine> lines, int c, double lineHeight) {
  final out = [lines[c]];
  for (var i = c + 1; i < lines.length && out.length < 8; i++) {
    final b = lines[i].box, last = out.last.box;
    final centred = ((b.left + b.right) - (last.left + last.right)).abs() < 6 && b.width < last.width;
    if (b.top < last.top || b.top - last.bottom > (centred ? last.height * 1.6 : lineHeight * 0.55) || (b.height - last.height).abs() > 3 || captionOf(lines[i].text) != null) break;
    if (lines[i].gap > lineHeight) break; // the first row of a table
    out.add(lines[i]);
  }
  return out;
}

String captionText(List<TextLine> lines, int c, double lineHeight) =>
    joinLines([for (final l in _captionLines(lines, c, lineHeight)) l.text], lines.map((l) => l.text).join('\n'));

Box captionBox(List<TextLine> lines, int c, double lineHeight) {
  final all = _captionLines(lines, c, lineHeight).map((l) => l.box);
  return Box(all.map((b) => b.left).reduce(min), lines[c].box.top, all.map((b) => b.right).reduce(max), all.last.bottom);
}
