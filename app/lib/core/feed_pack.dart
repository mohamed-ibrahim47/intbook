/// The feed-pack files every AI provider produces (design §5.6). M2 covers `books/<id>/map.json`.
library;

import '../import/extracted_book.dart';
import 'concept_map.dart';
import 'post.dart';

const int feedPackSchemaVersion = 1;

class FeedPackError implements Exception {
  FeedPackError(this.message);
  final String message;
  @override
  String toString() => 'FeedPackError: $message';
}

Map<String, Object?> mapFileToJson(String bookId, ExtractedBook book, ConceptMap map) {
  final own = map.concepts.values.where((c) => c.bookId == bookId).toList()
    ..sort((a, b) => a.firstUnit.compareTo(b.firstUnit));
  return {
    'schemaVersion': feedPackSchemaVersion,
    'bookId': bookId,
    'title': book.title,
    'chapters': [for (final c in book.chapters) c.toJson()],
    'concepts': [
      for (final c in own)
        {
          'id': c.id,
          'name': c.name,
          'summary': c.summary,
          'units': List<int>.of(c.units),
          'prerequisites': (map.prereqsOf(c.id).toList()..sort()),
        }
    ],
  };
}

/// Parses and validates a map file. Throws [FeedPackError] on anything unexpected.
ConceptMap mapFileFromJson(Map<String, Object?> json) {
  T field<T>(Map m, String name, String where) {
    final v = m[name];
    if (v is! T) throw FeedPackError('$where: "$name" missing or not ${T.toString()}');
    return v;
  }

  final version = json['schemaVersion'];
  if (version != feedPackSchemaVersion) {
    throw FeedPackError('schemaVersion $version not supported (expected $feedPackSchemaVersion)');
  }
  final bookId = field<String>(json, 'bookId', 'map');
  field<String>(json, 'title', 'map');
  field<List>(json, 'chapters', 'map');
  final raw = field<List>(json, 'concepts', 'map');

  final concepts = <String, Concept>{};
  final prereqs = <String, Set<String>>{};
  for (final (i, item) in raw.indexed) {
    if (item is! Map) throw FeedPackError('concepts[$i] is not an object');
    final where = 'concepts[$i]';
    final id = field<String>(item, 'id', where);
    final units = field<List>(item, 'units', where);
    if (units.any((u) => u is! int)) throw FeedPackError('$where: units must be integers');
    final pre = field<List>(item, 'prerequisites', where);
    if (pre.any((p) => p is! String)) throw FeedPackError('$where: prerequisites must be strings');
    final prefix = '$bookId:';
    if (!id.startsWith(prefix)) throw FeedPackError('$where: id "$id" does not belong to book $bookId');
    concepts[id] = Concept(
      id: id,
      bookId: bookId,
      key: id.substring(prefix.length),
      name: field<String>(item, 'name', where),
      summary: field<String>(item, 'summary', where),
      units: units.cast<int>(),
    );
    if (pre.isNotEmpty) prereqs[id] = pre.cast<String>().toSet();
  }
  for (final e in prereqs.entries) {
    for (final p in e.value) {
      if (!concepts.containsKey(p)) throw FeedPackError('${e.key}: unknown prerequisite "$p"');
    }
  }
  return ConceptMap(concepts: concepts, prereqs: prereqs);
}

/// `feed/<batchId>.json`: a batch of posts (design §5.6).
Map<String, Object?> postsFileToJson(String batchId, List<Post> posts) => {
      'schemaVersion': feedPackSchemaVersion,
      'batchId': batchId,
      'posts': [for (final p in posts) p.toJson()],
    };

List<Post> postsFileFromJson(Map<String, Object?> j) {
  if (j['schemaVersion'] != feedPackSchemaVersion) throw FeedPackError('unsupported schemaVersion ${j['schemaVersion']}');
  final posts = j['posts'];
  if (posts is! List || posts.any((p) => p is! Map)) throw FeedPackError('"posts" must be a list of objects');
  return [for (final p in posts) Post.fromJson(p as Map)];
}
