/// The smallest piece of book text the app cites: a PDF page or an EPUB section.
class TextUnit {
  const TextUnit({
    required this.bookId,
    required this.index,
    required this.chapter,
    required this.label,
    required this.text,
  });

  final String bookId;

  /// 0-based, contiguous per book.
  final int index;

  /// Index of the chapter this unit belongs to.
  final int chapter;

  /// What a citation shows: "p. 97" or "§ 5. Replication › Leaders".
  final String label;
  final String text;

  Map<String, Object?> toJson() =>
      {'bookId': bookId, 'index': index, 'chapter': chapter, 'label': label, 'text': text};

  factory TextUnit.fromJson(Map<String, Object?> j) => TextUnit(
        bookId: j['bookId'] as String,
        index: j['index'] as int,
        chapter: j['chapter'] as int,
        label: j['label'] as String,
        text: j['text'] as String,
      );

  @override
  bool operator ==(Object o) =>
      o is TextUnit &&
      o.bookId == bookId &&
      o.index == index &&
      o.chapter == chapter &&
      o.label == label &&
      o.text == text;

  @override
  int get hashCode => Object.hash(bookId, index, chapter, label, text);
}

/// A run of units; `firstUnit` and `lastUnit` are inclusive.
class Chapter {
  const Chapter({required this.index, required this.title, required this.firstUnit, required this.lastUnit});

  final int index;
  final String title;
  final int firstUnit;
  final int lastUnit;

  Map<String, Object?> toJson() => {'index': index, 'title': title, 'firstUnit': firstUnit, 'lastUnit': lastUnit};

  factory Chapter.fromJson(Map<String, Object?> j) => Chapter(
        index: j['index'] as int,
        title: j['title'] as String,
        firstUnit: j['firstUnit'] as int,
        lastUnit: j['lastUnit'] as int,
      );

  @override
  bool operator ==(Object o) =>
      o is Chapter && o.index == index && o.title == title && o.firstUnit == firstUnit && o.lastUnit == lastUnit;

  @override
  int get hashCode => Object.hash(index, title, firstUnit, lastUnit);

  @override
  String toString() => 'Chapter($index "$title" $firstUnit–$lastUnit)';
}

/// A claim's evidence: a short verbatim quote from one unit of a book.
class Citation {
  const Citation({required this.bookId, required this.unit, required this.quote});

  final String bookId;
  final int unit;
  final String quote;

  Map<String, Object?> toJson() => {'bookId': bookId, 'unit': unit, 'quote': quote};

  factory Citation.fromJson(Map<String, Object?> j) =>
      Citation(bookId: j['bookId'] as String, unit: j['unit'] as int, quote: j['quote'] as String);

  @override
  bool operator ==(Object o) => o is Citation && o.bookId == bookId && o.unit == unit && o.quote == quote;

  @override
  int get hashCode => Object.hash(bookId, unit, quote);
}
