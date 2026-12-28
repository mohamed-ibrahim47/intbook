/// Which of a book's figures belongs to a post. Works on the stored page text alone, so most posts are settled
/// without opening the book.
library;

import 'dart:math';

import 'book_pictures.dart';
import 'post.dart';
import 'quote_check.dart';
import 'text_unit.dart';
import 'words.dart';

final _mention = RegExp(r'\b(?:[Ff]igures?|[Ff]ig\.?)\s*((?:\d+|[A-Z])(?:[-.–‐]\d+)+|\d+)');

/// The number in a line that starts a figure's caption, or null.
String? captionNumber(String line) {
  final c = captionOf(line);
  return c?.type == PictureType.figure ? c!.number : null;
}

/// Posts that can carry a figure: lessons and plain follow-ups. The others already have their own picture (slides,
/// large type) or hide their answer.
bool takesFigure(Post p) => p.kind == PostKind.text && !const {'pitfall', 'why', 'scenario', 'recall'}.contains(p.angle);

typedef FigureRef = ({int unit, String number});

/// How far from the quote "Figure 5-3" may stand and still be about it: this close by itself, or a few sentences
/// away if the caption shares a word with the post.
const _beside = 120, _near = 300;

/// The figure that shows what [p] teaches, or null. [pages] holds the cited pages and their neighbours. Either the
/// book itself names the figure right where the quote is, or the caption on the cited page speaks of the idea.
FigureRef? figureFor(Post p, String conceptName, Map<int, TextUnit> pages) {
  final captions = {for (final e in pages.entries) e.key: _captions(e.value.text)};
  final idea = wordsOf(conceptName);
  final told = {...idea, ...wordsOf(p.title), ...wordsOf(p.body), for (final c in p.citations) ...wordsOf(c.quote)};
  for (final c in p.citations) {
    final text = pages[c.unit]?.text;
    final at = text == null ? null : locateQuote(text, c.quote);
    if (at == null) continue;
    int away(Match m) => max(0, max(at.start - m.end, m.start - at.end));
    final mentions = [for (final m in _mention.allMatches(text!)) if (away(m) <= _near) m]..sort((a, b) => away(a).compareTo(away(b)));
    for (final m in mentions) {
      final number = pictureNumber(m[1]!);
      for (final unit in [c.unit, c.unit + 1, c.unit - 1]) {
        final caption = captions[unit]?[number];
        if (caption != null && (away(m) <= _beside || wordsOf(caption).intersection(told).isNotEmpty)) return (unit: unit, number: number);
      }
    }
  }
  FigureRef? best;
  var most = 1;
  for (final unit in {for (final c in p.citations) c.unit}) {
    for (final e in (captions[unit] ?? const <String, String>{}).entries) {
      final words = wordsOf(e.value);
      final shared = words.intersection(told).length;
      if (shared > most && words.intersection(idea).isNotEmpty) {
        most = shared;
        best = (unit: unit, number: e.key);
      }
    }
  }
  return best;
}

/// Captions of a page by number, each with the line after it when it runs on.
Map<String, String> _captions(String text) {
  final lines = text.split(RegExp(r'[\r\n]+'));
  return {
    for (final (i, l) in lines.indexed)
      ?captionNumber(l): l.trimRight().endsWith('.') || i + 1 == lines.length ? l : '$l ${lines[i + 1]}'
  };
}
