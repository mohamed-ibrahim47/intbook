/// Text normalising shared by the quote check and concept matching.
library;

final _lineBreakHyphen = RegExp(r'(\p{L})[-‐]\s*\r?\n\s*(\p{L})', unicode: true);
final _whitespace = RegExp(r'\s+');

/// The soft hyphen, and what some PDFs put in the place of a hyphen at a line end.
final _oddHyphens = RegExp('[\u00AD\u0002\uFFFE]');
const _ligatures = {'ﬀ': 'ff', 'ﬁ': 'fi', 'ﬂ': 'fl', 'ﬃ': 'ffi', 'ﬄ': 'ffl'};
const _punctuation = {'‘': "'", '’': "'", '“': '"', '”': '"', '–': '-', '—': '-'};

/// Makes PDF/EPUB text and AI-written quotes comparable: joins words split at a line
/// break (ASCII `-` or O'Reilly's U+2010), drops soft hyphens, expands ligatures,
/// straightens quotes and dashes, collapses whitespace, lowercases, trims.
String normalizeForMatch(String s) {
  var t = s.replaceAll(_oddHyphens, '');
  t = t.replaceAllMapped(_lineBreakHyphen, (m) => '${m[1]}${m[2]}');
  _ligatures.forEach((k, v) => t = t.replaceAll(k, v));
  _punctuation.forEach((k, v) => t = t.replaceAll(k, v));
  return t.replaceAll(_whitespace, ' ').toLowerCase().trim();
}

final _hyphensAndSpace = RegExp(r'[-\s]');

/// A looser form for the quote check's second pass: [normalizeForMatch] without any hyphens or
/// whitespace, so "single‐\nleader" matches "single-leader" and "log.seg\nment.ms" matches "log.segment.ms".
String compactForMatch(String s) => normalizeForMatch(s).replaceAll('‐', '-').replaceAll(_hyphensAndSpace, '');

final _nonAlnum = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// Stable key for a concept name, so "Replicas" in chapter 3 and "Replica" in chapter 5 merge.
/// Only the last word is singularised.
String conceptKey(String name) {
  final words = name.toLowerCase().replaceAll(_nonAlnum, ' ').trim().split(' ').where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '';
  final last = words.last;
  if (last.endsWith('ies') && last.length > 4) {
    words[words.length - 1] = '${last.substring(0, last.length - 3)}y';
  } else if (last.endsWith('s') && !last.endsWith('ss') && last.length > 3) {
    words[words.length - 1] = last.substring(0, last.length - 1);
  }
  return words.join(' ');
}
