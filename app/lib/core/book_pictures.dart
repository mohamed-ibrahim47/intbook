/// The pictures a book already has: figures, tables and code with a caption. Which there are, what they are called
/// and what the book says about them is read from the stored page text alone.
library;

import 'dart:math';

import 'text_unit.dart';

enum PictureType { figure, table, code }

/// A picture's place in its book: the page it stands on and its number there.
class BookPicture {
  const BookPicture({required this.unit, required this.type, required this.number, this.title = ''});
  final int unit;
  final PictureType type;

  /// "5-3".
  final String number;

  /// The caption without "Figure 5-3.".
  final String title;

  @override
  bool operator ==(Object other) => other is BookPicture && other.unit == unit && other.type == type && other.number == number;
  @override
  int get hashCode => Object.hash(unit, type, number);
  @override
  String toString() => '${type.name} $number on $unit';
}

final _caption = RegExp(r'^\s*(Figure|FIGURE|Fig\.?|Table|TABLE|Example|EXAMPLE|Listing|LISTING)\s*((?:\d+|[A-Z](?![A-Za-z]))(?:[-.–‐]\d+)*)\s*(.*)$');
final _afterNumber = RegExp(r'^[.:|—–\-\p{Lu}\d“"(]', unicode: true);
final _partOf = RegExp(r'^\([a-z]\)\s+\p{Ll}', unicode: true); // "Figure 13.4(b) shows another …"
final _leaders = RegExp(r'\.{4,}'); // a list of figures

typedef Caption = ({PictureType type, String number, String title});

/// What a caption line says, or null. "Figure 5-3 shows how…" is a sentence, not a caption.
Caption? captionOf(String line) {
  final m = _caption.firstMatch(line);
  if (m == null) return null;
  final type = switch (m[1]![0]) { 'F' => PictureType.figure, 'T' => PictureType.table, _ => PictureType.code };
  final number = pictureNumber(m[2]!), rest = m[3]!.trim();
  if (type != PictureType.figure && !number.contains(RegExp('[-.]'))) return null; // "Example 145" is a contents line
  if (rest.isNotEmpty && (!_afterNumber.hasMatch(rest) || _partOf.hasMatch(rest))) return null;
  if (_leaders.hasMatch(rest) || rest.toLowerCase().contains('(continued)')) return null;
  return (type: type, number: number, title: _title(rest));
}

/// Books mix three kinds of dashes in one number.
String pictureNumber(String s) => s.replaceAll(RegExp('[–‐]'), '-');

String _title(String afterNumber) => afterNumber
    .replaceFirst(RegExp(r'^[.:|—–\-]\s*'), '')
    .replaceFirstMapped(RegExp(r'([.”"’)])[a-z]$'), (m) => m[1]!) // the letter of a footnote
    .replaceFirst(RegExp(r'\.$'), '')
    .trim();

/// The first sentence of a caption, and the rest of it.
({String title, String rest}) splitCaption(String title) {
  final all = _sentences(title);
  if (all.length < 2) return (title: title, rest: '');
  return (title: all.first.replaceFirst(RegExp(r'\.$'), ''), rest: all.skip(1).join(' '));
}

/// The pictures of one page, by their captions.
List<BookPicture> picturesOn(TextUnit page) {
  final lines = page.text.split(_lineEnd);
  final full = _fullLine(lines);
  final out = <(PictureType, String), BookPicture>{};
  for (final (i, l) in lines.indexed) {
    final c = captionOf(l);
    if (c == null) continue;
    // The caption goes on while its lines are full, or starts under its number.
    final told = [if (c.title.isNotEmpty) l.trim().substring(l.trim().lastIndexOf(c.title))];
    for (var k = i + 1; k < lines.length && k < i + 4; k++) {
      final next = lines[k].trim(), last = told.lastOrNull ?? '';
      if (next.isEmpty || captionOf(next) != null || last.endsWith('.')) break;
      if (told.isEmpty ? !_starts.hasMatch(next) : c.title.isNotEmpty && lines[k - 1].trim().length < full * 0.72) break;
      if (c.type != PictureType.figure && told.isNotEmpty) break; // the first row of the table
      // "Scalability" on its own line is the next heading, unless the caption can't have ended yet.
      if (told.isNotEmpty && _heading.hasMatch(next) && !_goesOn.hasMatch(last)) break;
      told.add(next);
    }
    final title = _title(joinLines(told, page.text));
    final known = out[(c.type, c.number)];
    if (known == null || known.title.isEmpty) out[(c.type, c.number)] = BookPicture(unit: page.index, type: c.type, number: c.number, title: title);
  }
  return [...out.values];
}

final _heading = RegExp(r'^\p{Lu}[\p{L}\d-]*(?: \S+){0,2}$', unicode: true);
final _goesOn = RegExp(r'(?:[-‐,:\u0002\uFFFE\u00AD]|\b(?:a|an|the|of|in|on|to|by|for|with|from|and|or|as|at|its|is|are|using|via|between|into))$');
final _lineEnd = RegExp(r'\r?\n|\r');

/// Fewer characters than this say nothing about a picture; more than this is not read under one.
const _least = 60, _most = 420;

/// What the book itself says about [p]: the sentence that names it and the ones after it, word for word, from its
/// own page, the one before or the one after. Null when it only stands there.
({int unit, List<String> sentences})? aboutPicture(BookPicture p, Map<int, TextUnit> pages) {
  final word = switch (p.type) { PictureType.figure => r'(?:Figure|Fig\.)', PictureType.table => 'Table', PictureType.code => '(?:Example|Listing)' };
  final number = RegExp.escape(p.number).replaceAll('-', '[-–‐]');
  final name = RegExp('\\b$word\\s*$number(?![\\d]|[-.–‐]\\d)', caseSensitive: false);
  ({int unit, List<String> sentences})? best;
  var length = 0;
  for (final unit in [p.unit, p.unit - 1, p.unit + 1]) {
    final text = pages[unit]?.text;
    if (text == null) continue;
    if (!name.hasMatch(text)) continue;
    for (final paragraph in _paragraphs(text)) {
      if (!name.hasMatch(paragraph.join(' '))) continue;
      final all = _sentences(joinLines(paragraph, text));
      final at = all.indexWhere(name.hasMatch);
      if (at < 0) continue;
      final said = <String>[];
      var n = 0;
      for (final s in all.skip(at)) {
        if (!_whole(s) || n + s.length > _most) break;
        said.add(s);
        n += s.length + 1;
      }
      if (n < _least || n <= length) continue;
      best = (unit: unit, sentences: said);
      length = n;
      if (n > _most ~/ 3) return best;
    }
  }
  return best;
}

// "6Schema changes…" is a footnote.
final _starts = RegExp(r'^[“"(]?(?:\p{Lu}|\d+[ ,.%])', unicode: true), _ends = RegExp(r'[.?!][”"’)]?$');
final _listStart = RegExp(r':\s*\d+\.$');
bool _whole(String s) => _starts.hasMatch(s) && _ends.hasMatch(s) && !_listStart.hasMatch(s);

/// How long the page's lines are when nothing ends in them.
int _fullLine(List<String> lines) {
  final lengths = [for (final l in lines) if (l.trim().isNotEmpty) l.trim().length]..sort();
  return lengths.isEmpty ? 0 : lengths[(lengths.length * 0.8).floor().clamp(0, lengths.length - 1)];
}

/// The page's running text as paragraphs. A line that ends early closes a paragraph, so a heading
/// never becomes the start of a sentence. Captions are left out.
List<List<String>> _paragraphs(String text) {
  final lines = [for (final l in text.split(_lineEnd)) if (l.trim().isNotEmpty) l.trim()];
  if (lines.isEmpty) return const [];
  final full = _fullLine(lines);
  final out = <List<String>>[];
  var open = <String>[];
  void close() {
    if (open.isNotEmpty) out.add(open);
    open = [];
  }

  for (final l in lines) {
    if (captionOf(l) != null) {
      close();
      continue;
    }
    if (l.startsWith(RegExp('[•▪■❑]'))) close();
    open.add(l);
    if (l.length < full * 0.72 && !l.endsWith('-') && !l.endsWith('‐') && !l.contains(_oddHyphens)) close();
  }
  close();
  return out;
}

final _oddHyphens = RegExp('[\u0002\uFFFE\u00AD]');
final _noWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
final _brokenWord = RegExp(r'([\p{L}\p{N}]+)(?:[-‐]\n|[\u0002\uFFFE]\n?|\u00AD\n)(\p{Ll}[\p{L}\p{N}]*)', unicode: true);

/// Lines of a page as one line. A word broken at a line end is joined; "multiple-choice" keeps its hyphen when the page has it
/// that way, or both halves as words of their own.
String joinLines(List<String> lines, String page) {
  late final words = {for (final w in page.replaceAll(_brokenWord, ' ').toLowerCase().split(_noWord)) w};
  bool has(String word) => words.contains(word.toLowerCase());
  return lines
      .map((l) => l.trim())
      .join('\n')
      .replaceAllMapped(_brokenWord, (m) {
        final a = m[1]!, b = m[2]!;
        return !has('$a$b') && (page.contains('$a-$b') || page.contains('$a‐$b') || (has(a) && has(b))) ? '$a-$b' : '$a$b';
      })
      .replaceAll(RegExp(r'[-‐]\n'), '-')
      .replaceAll(_oddHyphens, '')
      .replaceAll('‐', '-')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

const _short = {'e.g', 'i.e', 'etc', 'vs', 'fig', 'figs', 'eq', 'sec', 'sect', 'ch', 'no', 'dr', 'mr', 'mrs', 'ms', 'st', 'al', 'cf', 'approx', 'inc'};

List<String> _sentences(String text) {
  final out = <String>[];
  var from = 0;
  for (final m in RegExp(r'[.?!][”"’)]?\s+(?=[“"(]?[\p{Lu}\d])', unicode: true).allMatches(text)) {
    final word = text.substring(max(from, m.start - 8), m.start).split(RegExp(r'[\s(]')).last.toLowerCase();
    if (text[m.start] == '.' && (_short.contains(word) || (word.length == 1 && RegExp('[a-z]').hasMatch(word)))) continue;
    out.add(text.substring(from, m.end).trim());
    from = m.end;
  }
  final rest = text.substring(from).trim();
  if (rest.isNotEmpty) out.add(rest);
  return out;
}
