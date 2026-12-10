import '../core/text_unit.dart';

/// A book turned into text units and chapters, ready to store.
class ExtractedBook {
  ExtractedBook({
    required this.bookId,
    required this.title,
    required this.format,
    required this.units,
    required this.chapters,
  }) {
    _checkCover();
  }

  final String bookId;
  final String title;

  /// 'pdf' or 'epub'.
  final String format;
  final List<TextUnit> units;
  final List<Chapter> chapters;

  /// Chapters must be sorted, contiguous, start at unit 0 and end at the last unit.
  void _checkCover() {
    var next = 0;
    for (final c in chapters) {
      if (c.firstUnit != next || c.lastUnit < c.firstUnit) {
        throw ArgumentError('chapter ${c.index} covers ${c.firstUnit}–${c.lastUnit}, expected to start at $next');
      }
      next = c.lastUnit + 1;
    }
    if (next != units.length) {
      throw ArgumentError('chapters cover $next units, book has ${units.length}');
    }
  }

  Map<String, Object?> toJson() => {
        'bookId': bookId,
        'title': title,
        'format': format,
        'units': [for (final u in units) u.toJson()],
        'chapters': [for (final c in chapters) c.toJson()],
      };

  factory ExtractedBook.fromJson(Map<String, Object?> j) => ExtractedBook(
        bookId: j['bookId'] as String,
        title: j['title'] as String,
        format: j['format'] as String,
        units: [for (final u in j['units'] as List) TextUnit.fromJson((u as Map).cast<String, Object?>())],
        chapters: [for (final c in j['chapters'] as List) Chapter.fromJson((c as Map).cast<String, Object?>())],
      );

  @override
  bool operator ==(Object other) =>
      other is ExtractedBook &&
      other.bookId == bookId &&
      other.title == title &&
      other.format == format &&
      _listEq(other.units, units) &&
      _listEq(other.chapters, chapters);

  @override
  int get hashCode => Object.hash(bookId, title, format, Object.hashAll(units), Object.hashAll(chapters));
}

bool _listEq<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
