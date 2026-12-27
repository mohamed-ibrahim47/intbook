import '../core/chapter_names.dart';
import '../core/text_unit.dart';
import 'extracted_book.dart';
import 'pdf_source.dart';

/// Thrown for scanned PDFs: too little text to teach from (design: no OCR in v1).
class ImageOnlyPdfException implements Exception {
  ImageOnlyPdfException(this.avgChars);
  final double avgChars;
  @override
  String toString() => 'This PDF has almost no text (${avgChars.toStringAsFixed(0)} characters per page). '
      'Scanned books are not supported yet.';
}

/// Average characters per sampled page below which a PDF counts as image-only.
const imageOnlyThreshold = 200;
const _samplePages = 30;
const _windowSize = 20;

Future<ExtractedBook> extractPdf(PdfSource src, {required String bookId, required String fallbackTitle}) async {
  final n = src.pageCount;
  final sample = n <= _samplePages ? List.generate(n, (i) => i) : List.generate(_samplePages, (i) => i * n ~/ _samplePages);
  var total = 0;
  for (final i in sample) {
    total += (await src.pageText(i)).length;
  }
  final avg = sample.isEmpty ? 0.0 : total / sample.length;
  if (avg < imageOnlyThreshold) throw ImageOnlyPdfException(avg);

  final chapters = chaptersFromOutline(await src.outline(), n);
  final chapterOf = List<int>.filled(n, 0);
  for (final c in chapters) {
    for (var i = c.firstUnit; i <= c.lastUnit; i++) {
      chapterOf[i] = c.index;
    }
  }
  final labels = _fillPrintedLabels([for (var i = 0; i < n; i++) await src.pageLabel(i)]);
  final units = <TextUnit>[];
  for (var i = 0; i < n; i++) {
    final label = labels[i];
    units.add(TextUnit(
      bookId: bookId,
      index: i,
      chapter: chapterOf[i],
      label: label == null ? 'p. ${i + 1}' : (_bareNumber.hasMatch(label) ? 'p. $label' : label),
      text: stripRunningLines(await src.pageText(i)),
    ));
  }
  final title = (await src.title())?.trim();
  return ExtractedBook(
    bookId: bookId,
    title: readable(title == null || saysNothing(title) ? fallbackTitle : title),
    format: 'pdf',
    units: units,
    chapters: chapters,
  );
}

final _bareNumber = RegExp(r'^(\d+|[ivxlcdm]+)$', caseSensitive: false);
const _labelSearch = 3;

/// Printed numbers are trusted only when at least half the pages have one (otherwise every page
/// uses its file number, so citations never mix two numbering systems). Pages without one, such
/// as chapter openings, get the nearest arabic neighbour's number shifted by the distance.
List<String?> _fillPrintedLabels(List<String?> raw) {
  final present = raw.where((l) => l != null).length;
  if (raw.isEmpty || present * 2 < raw.length) return List<String?>.filled(raw.length, null);
  final out = List<String?>.of(raw);
  for (var i = 0; i < raw.length; i++) {
    if (raw[i] != null) continue;
    for (var d = 1; d <= _labelSearch && out[i] == null; d++) {
      for (final j in [i - d, i + d]) {
        if (j < 0 || j >= raw.length) continue;
        final v = int.tryParse(raw[j] ?? '');
        if (v != null && v + (i - j) >= 1) {
          out[i] = '${v + (i - j)}';
          break;
        }
      }
    }
  }
  return out;
}
final _chapterLike = RegExp(r'^((chapter|appendix)\s+[0-9a-z]+\b|\d+[.:]\s|[A-H]\.\s)', caseSensitive: false);
final _partLike = RegExp(r'^(part\b|[IVXLC]+\.\s)', caseSensitive: false);
final _upperRomanPart = RegExp(r'^[IVXLC]+\.\s');

bool _isPart(String title) => title.toLowerCase().startsWith('part') || _upperRomanPart.hasMatch(title);

/// Chapters from the PDF outline. Books nest chapters differently (Kafka: depth 0; DDIA: under
/// Parts at depth 1; Database Internals: Parts and chapters mixed), so chapter-like titles at
/// depth 0–1 win when there are at least 3; Parts are skipped; pages before the first chapter
/// become "Front matter". Without a usable outline, fixed windows of 20 units.
List<Chapter> chaptersFromOutline(List<OutlineEntry> outline, int unitCount) {
  final shallow = outline.where((e) => e.depth <= 1 && e.pageIndex >= 0 && e.pageIndex < unitCount).toList();
  final chapterLike = shallow.where((e) => _chapterLike.hasMatch(e.title) && !_partLike.hasMatch(e.title)).toList();

  List<OutlineEntry> starts;
  if (chapterLike.length >= 3) {
    final firstPage = chapterLike.first.pageIndex;
    starts = shallow
        .where((e) =>
            chapterLike.contains(e) || (e.depth == 0 && e.pageIndex > firstPage && !_isPart(e.title)))
        .toList();
  } else {
    starts = shallow.where((e) => e.depth == 0).toList();
  }

  final kept = <OutlineEntry>[];
  for (final e in starts) {
    if (kept.isEmpty || e.pageIndex > kept.last.pageIndex) kept.add(e);
  }

  if (kept.isEmpty) {
    if (unitCount == 0) return const [];
    return [
      for (var i = 0, k = 0; i < unitCount; i += _windowSize, k++)
        Chapter(
          index: k,
          title: 'Part ${k + 1}',
          firstUnit: i,
          lastUnit: (i + _windowSize < unitCount ? i + _windowSize : unitCount) - 1,
        ),
    ];
  }

  final ranges = <(String, int)>[
    if (kept.first.pageIndex > 0) ('Front matter', 0),
    for (final e in kept) (e.title, e.pageIndex),
  ];
  return [
    for (var i = 0; i < ranges.length; i++)
      Chapter(
        index: i,
        title: ranges[i].$1,
        firstUnit: ranges[i].$2,
        lastUnit: i + 1 < ranges.length ? ranges[i + 1].$2 - 1 : unitCount - 1,
      ),
  ];
}

final _footer = RegExp(r'^.{2,80}?\s+\|\s+(\d{1,4}|[ivxlcdm]{1,7})$', caseSensitive: false);
final _header = RegExp(r'^(\d{1,4}|[ivxlcdm]{1,7})\s+\|\s+.{2,80}$', caseSensitive: false);

/// Removes the running footer/header line (first or last non-empty line) that carries the printed
/// page number, so a quote running across a page break is not split by it. The label keeps the number.
String stripRunningLines(String text) {
  final lines = text.split(RegExp(r'\r?\n'));
  bool running(String l) => _footer.hasMatch(l.trim()) || _header.hasMatch(l.trim());
  final first = lines.indexWhere((l) => l.trim().isNotEmpty);
  if (first == -1) return text;
  final last = lines.lastIndexWhere((l) => l.trim().isNotEmpty);
  final drop = <int>{if (running(lines[last])) last, if (running(lines[first])) first};
  if (drop.isEmpty) return text;
  return [for (var i = 0; i < lines.length; i++) if (!drop.contains(i)) lines[i]].join('\n').trim();
}

/// Reads the printed page number from an O'Reilly-style running footer or header
/// ("Replication | 97", "28 | Chapter 2: …", "xii | Preface") on the first or last line.
String? printedPageNumber(String text) {
  final lines = text.split(RegExp(r'\r?\n')).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  if (lines.isEmpty) return null;
  for (final line in {lines.last, lines.first}) {
    final m = _footer.firstMatch(line) ?? _header.firstMatch(line);
    if (m != null) return m.group(1);
  }
  return null;
}
