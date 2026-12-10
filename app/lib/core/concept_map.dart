/// One idea a book teaches, with the units that explain it.
class Concept {
  const Concept({
    required this.id,
    required this.bookId,
    required this.key,
    required this.name,
    required this.summary,
    required this.units,
  });

  /// `'$bookId:$key'`.
  final String id;
  final String bookId;

  /// [conceptKey] of the name; merges "Replicas" and "Replica" within a book.
  final String key;
  final String name;
  final String summary;

  /// Unit indexes that explain this concept, ascending.
  final List<int> units;

  int get firstUnit => units.isEmpty ? 1 << 30 : units.first;

  @override
  bool operator ==(Object other) =>
      other is Concept &&
      other.id == id &&
      other.bookId == bookId &&
      other.key == key &&
      other.name == name &&
      other.summary == summary &&
      other.units.length == units.length &&
      Iterable<int>.generate(units.length).every((i) => other.units[i] == units[i]);

  @override
  int get hashCode => Object.hash(id, bookId, key, name, summary, Object.hashAll(units));

  @override
  String toString() => 'Concept($id)';
}

/// All concepts across books plus "learn this first" edges.
class ConceptMap {
  const ConceptMap({required this.concepts, required this.prereqs, this.links = const {}});

  ConceptMap.empty() : this(concepts: {}, prereqs: {});

  final Map<String, Concept> concepts;

  /// conceptId -> ids of the concepts to learn first.
  final Map<String, Set<String>> prereqs;

  Set<String> prereqsOf(String id) => prereqs[id] ?? const {};

  /// Cross-book "same concept" links (design §5.3.4), both directions.
  final Map<String, Set<String>> links;

  Set<String> linkedTo(String id) => links[id] ?? const {};
}
