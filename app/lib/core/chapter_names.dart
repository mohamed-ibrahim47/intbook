import 'concept_map.dart';

final _blanks = RegExp(r'[\x00-\x1F\s]+');
final _program = RegExp(r'^microsoft (?:word|powerpoint) - ', caseSensitive: false);
final _extension = RegExp(r'\.(?:jpe?g|png|gif|bmp|tiff?|webp|svg|pdf|djvu?|docx?|pptx?|odt|indd|x?html?|xml|txt|md|rtf|epub)$', caseSensitive: false);

/// [title] without what only a computer needed: the file extension, the program's name, underscores for spaces.
String readable(String title) {
  final t = title.replaceAll(_blanks, ' ').trim().replaceFirst(_program, '').replaceFirst(_extension, '').trim();
  return t.contains(' ') ? t : t.replaceAll('_', ' ').trim();
}

/// Words that name a kind of file or part. With only a number beside them they say nothing.
const _kinds = {
  'img', 'image', 'images', 'pic', 'picture', 'photo', 'scan', 'scanned', 'screenshot', 'camscanner', 'dsc', 'dscn', 'dscf', 'pxl', //
  'page', 'pages', 'pg', 'p', 'slide', 'slides', 'sheet', 'folio', 'figure', 'fig', 'untitled', 'djvu', 'document', 'doc', 'file', 'copy', //
  'new', 'blank', 'bookmark', 'layout', 'frame', 'artboard', 'split', 'index', 'html', 'xhtml', 'text', 'body', 'content', 'of', //
  'section', 'sec', 'part', 'chapter', 'chap', 'ch', 'unit', 'lesson', 'module', 'lecture', 'lec', 'topic', 'week', 'day', 'session', 'volume', 'vol', //
  'صورة', 'صفحة', 'شريحة', 'فصل', 'الفصل', 'باب', 'الباب', 'جزء', 'الجزء', 'قسم', 'القسم', 'وحدة', 'الوحدة', 'درس', 'الدرس', 'محاضرة', 'المحاضرة', //
};

/// Say nothing even without a number.
const _empty = {'img', 'untitled', 'djvu', 'dsc', 'camscanner', 'screenshot'};
const _counting = {
  'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve', //
  'الأول', 'الثاني', 'الثالث', 'الرابع', 'الخامس', 'السادس', 'السابع', 'الثامن', 'التاسع', 'العاشر', //
  'الأولى', 'الثانية', 'الثالثة', 'الرابعة', 'الخامسة', 'السادسة', 'السابعة', 'الثامنة', 'التاسعة', 'العاشرة', //
};
final _letter = RegExp(r'\p{L}', unicode: true);
final _parts = RegExp(r'[\p{L}\p{M}]+|\p{N}+', unicode: true);
final _number = RegExp(r'^\p{N}+$', unicode: true);
final _roman = RegExp(r'^(?=.)x{0,3}(?:ix|iv|v?i{0,3})$');
final _romanAlone = RegExp(r'^(?=[xvi])x{0,3}(?:ix|iv|v?i{0,3})[.)]?$');
final _counter = RegExp(r'^\p{L}{1,4}[ -]?0\d+$', unicode: true); // abc_001
final _code = RegExp(r'^(?=.*\d)[0-9a-f-]{16,}$');

/// Whether a title stored in a file tells a reader nothing: "img_01", "Slide 12", "page0007.jpg", "Part II".
/// Scans and exported slides come with such chapter names.
bool saysNothing(String title) {
  final t = readable(title).toLowerCase();
  if (!_letter.hasMatch(t) || _romanAlone.hasMatch(t) || _counter.hasMatch(t) || _code.hasMatch(t)) return true;
  var kind = false, enough = false;
  for (final m in _parts.allMatches(t)) {
    final w = m[0]!;
    if (_kinds.contains(w)) {
      kind = true;
      enough |= _empty.contains(w);
    } else if (_number.hasMatch(w) || _roman.hasMatch(w) || _counting.contains(w)) {
      enough = true;
    } else {
      return false;
    }
  }
  return kind && enough;
}

/// A page label for people: "§ img_01 › Leaders" → "§ Leaders". Page numbers stay as they are.
String place(String label) {
  if (!label.startsWith('§ ')) return label;
  final parts = [for (final s in label.substring(2).split(' › ')) if (!saysNothing(s)) s];
  return parts.isEmpty ? '' : '§ ${parts.join(' › ')}';
}

/// Neighbouring nameless chapters are read as one part until it holds this many ideas.
const partIdeas = 8;

/// A part of a book as the reader sees it: a chapter, or neighbouring chapters whose names say nothing.
class BookPart {
  BookPart(this.key, this.title, this.ideas);

  /// The first chapter in it; -1 for ideas without a chapter.
  final int key;
  final String title;
  final List<Concept> ideas;
}

/// The idea most of the others in [ideas] build on; the first one when they are equal.
Concept mainIdea(List<Concept> ideas, ConceptMap map) {
  final uses = <String, int>{};
  for (final c in ideas) {
    for (final p in map.prereqsOf(c.id)) {
      if (p != c.id) uses[p] = (uses[p] ?? 0) + 1;
    }
  }
  return ideas.reduce((a, b) => (uses[b.id] ?? 0) > (uses[a.id] ?? 0) ? b : a);
}

/// One book's [ideas] (in reading order) by part. [titleOf] gives a chapter's stored title; a part whose title
/// says nothing is called by its main idea.
List<BookPart> partsOf(List<Concept> ideas, {required ConceptMap map, required Map<String, int> chapterOf, required String? Function(int chapter) titleOf}) {
  final chapters = <int, List<Concept>>{};
  for (final c in ideas) {
    (chapters[chapterOf[c.id] ?? -1] ??= []).add(c);
  }
  final out = <BookPart>[];
  var open = <Concept>[];
  int? openKey;
  void close() {
    if (openKey != null) out.add(BookPart(openKey!, mainIdea(open, map).name, open));
    openKey = null;
    open = [];
  }

  for (final k in chapters.keys.toList()..sort()) {
    if (k == -1) continue;
    final title = titleOf(k) ?? '';
    if (!saysNothing(title)) {
      close();
      out.add(BookPart(k, readable(title), chapters[k]!));
      continue;
    }
    openKey ??= k;
    open.addAll(chapters[k]!);
    if (open.length >= partIdeas) close();
  }
  close();
  if (chapters[-1] case final rest?) out.add(BookPart(-1, 'Other', rest));
  return out;
}
