import 'concept_map.dart';
import 'ordering.dart';

/// Map colours (design §5.5): not seen / seen / passed.
enum ConceptState { notSeen, seen, passed }

/// Columns taller than this wrap into extra columns so a big book stays readable.
const maxColumnRows = 12;

class MapNode {
  const MapNode({
    required this.id,
    required this.bookId,
    required this.name,
    required this.state,
    required this.next,
    required this.inOtherBook,
    required this.col,
    required this.row,
  });

  final String id;
  final String bookId;
  final String name;
  final ConceptState state;

  /// The next concept to learn (the bookmark-ribbon accent).
  final bool next;

  /// Linked to the same idea in another book ("in 2 books").
  final bool inOtherBook;

  /// Grid cell: column = prerequisite depth (wrapped), row within the column.
  final int col;
  final int row;
}

class MapEdge {
  const MapEdge(this.from, this.to);

  /// [from] is learnt before [to].
  final String from;
  final String to;
}

/// One topic (a book chapter) of the learning path.
class PathTopic {
  const PathTopic({required this.bookId, required this.title, required this.steps, required this.percent});
  final String bookId;
  final String title;
  final List<MapNode> steps;

  /// Share of steps seen or passed, 0..1.
  final double percent;
}

/// What the Map tab draws (design §5.8): a layered graph and a learning path, for all books or one.
class MapModel {
  const MapModel({required this.nodes, required this.edges, required this.nextId, required this.path, required this.columns, required this.rows});

  final List<MapNode> nodes;
  final List<MapEdge> edges;
  final String? nextId;
  final List<PathTopic> path;

  /// Grid size of the graph.
  final int columns;
  final int rows;

  /// [chapterOf]: concept → chapter index of its first unit; [chapterTitles]: '$bookId#$index' → title.
  factory MapModel.build({
    required ConceptMap map,
    required Set<String> seen,
    required Set<String> passed,
    required Map<String, int> chapterOf,
    required Map<String, String> chapterTitles,
    String? book,
    Set<String> pausedBooks = const {},
  }) {
    final visible = [for (final c in map.concepts.values) if (book == null || c.bookId == book) c]
      ..sort((a, b) => a.bookId != b.bookId ? a.bookId.compareTo(b.bookId) : a.firstUnit.compareTo(b.firstUnit));
    final ids = {for (final c in visible) c.id};
    final otherBooks = {for (final c in map.concepts.values) if (book != null && c.bookId != book) c.bookId};
    // A paused book is still drawn (progress is progress) but never holds "next".
    final nextId = nextConcepts(map, seen, count: 1, pausedBooks: {...otherBooks, ...pausedBooks}).firstOrNull?.id;

    final edges = [
      for (final c in visible)
        for (final p in map.prereqsOf(c.id))
          if (ids.contains(p) && p != c.id) MapEdge(p, c.id)
    ];

    // Depth = longest prerequisite chain; relaxation stops after n rounds, so cycles can't loop.
    final depth = {for (final id in ids) id: 0};
    for (var round = 0; round < ids.length; round++) {
      var changed = false;
      for (final e in edges) {
        final want = depth[e.from]! + 1;
        if (want > depth[e.to]! && want < ids.length) {
          depth[e.to] = want;
          changed = true;
        }
      }
      if (!changed) break;
    }

    final cell = <String, (int, int)>{};
    var col = 0, rows = 0;
    for (final d in (depth.values.toSet().toList()..sort())) {
      final members = [for (final c in visible) if (depth[c.id] == d) c.id];
      for (var i = 0; i < members.length; i += maxColumnRows) {
        final chunk = members.sublist(i, i + maxColumnRows > members.length ? members.length : i + maxColumnRows);
        for (var r = 0; r < chunk.length; r++) {
          cell[chunk[r]] = (col, r);
        }
        if (chunk.length > rows) rows = chunk.length;
        col++;
      }
    }

    ConceptState stateOf(String id) =>
        passed.contains(id) ? ConceptState.passed : (seen.contains(id) ? ConceptState.seen : ConceptState.notSeen);
    final nodes = [
      for (final c in visible)
        MapNode(
          id: c.id,
          bookId: c.bookId,
          name: c.name,
          state: stateOf(c.id),
          next: c.id == nextId,
          inOtherBook: map.linkedTo(c.id).any((o) => map.concepts[o]?.bookId != c.bookId),
          col: cell[c.id]!.$1,
          row: cell[c.id]!.$2,
        )
    ];

    final topics = <(String, int), List<MapNode>>{};
    for (final n in nodes) {
      (topics[(n.bookId, chapterOf[n.id] ?? -1)] ??= []).add(n);
    }
    final keys = topics.keys.toList()
      ..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : (a.$2 == -1 ? 1 << 20 : a.$2).compareTo(b.$2 == -1 ? 1 << 20 : b.$2));
    final path = [
      for (final k in keys)
        PathTopic(
          bookId: k.$1,
          title: k.$2 == -1 ? 'Other' : chapterTitles['${k.$1}#${k.$2}'] ?? 'Chapter ${k.$2 + 1}',
          steps: topics[k]!,
          percent: topics[k]!.where((n) => n.state != ConceptState.notSeen).length / topics[k]!.length,
        )
    ];
    return MapModel(nodes: nodes, edges: edges, nextId: nextId, path: path, columns: col, rows: rows);
  }
}
