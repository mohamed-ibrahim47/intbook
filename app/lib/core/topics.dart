import 'chapter_names.dart';
import 'concept_map.dart';
import 'map_model.dart' show ConceptState;

/// One idea of a topic, in reading order.
class TopicIdea {
  const TopicIdea({required this.id, required this.name, required this.state});
  final String id;
  final String name;
  final ConceptState state;
}

/// A circle above the feed: a part of a book (or a whole book of tiny chapters) and how much of it was read.
class Topic {
  const Topic({required this.key, required this.bookId, required this.title, required this.ideas});

  /// '$bookId#$chapter', or '$bookId#' for a whole book.
  final String key;
  final String bookId;
  final String title;
  final List<TopicIdea> ideas;

  int get total => ideas.length;
  int get done => ideas.where((i) => i.state != ConceptState.notSeen).length;
  double get percent => total == 0 ? 0 : done / total;

  /// The first idea not read yet.
  TopicIdea? get next => ideas.where((i) => i.state == ConceptState.notSeen).firstOrNull;
}

/// A book whose chapters hold fewer ideas than this on average is one topic: slide decks list every slide
/// as a chapter, and a circle per slide could only say 0 % or 100 %.
const minIdeasPerChapter = 2;

/// The topics of [bookTitles]' books, in library and reading order.
List<Topic> buildTopics({
  required ConceptMap map,
  required Set<String> seen,
  required Set<String> passed,
  required Map<String, int> chapterOf,
  required Map<String, String> chapterTitles,
  required Map<String, String> bookTitles,
}) {
  final byBook = <String, List<Concept>>{};
  for (final c in map.concepts.values) {
    if (bookTitles.containsKey(c.bookId)) (byBook[c.bookId] ??= []).add(c);
  }
  final out = <Topic>[];
  for (final MapEntry(key: bookId, value: bookTitle) in bookTitles.entries) {
    final concepts = (byBook[bookId] ?? const <Concept>[]).toList()..sort((a, b) => a.firstUnit.compareTo(b.firstUnit));
    if (concepts.isEmpty) continue;
    List<TopicIdea> ideas(List<Concept> cs) => [
          for (final c in cs)
            TopicIdea(
              id: c.id,
              name: c.name,
              state: passed.contains(c.id) ? ConceptState.passed : (seen.contains(c.id) ? ConceptState.seen : ConceptState.notSeen),
            )
        ];
    final parts = partsOf(concepts, map: map, chapterOf: chapterOf, titleOf: (k) => chapterTitles['$bookId#$k']);
    if (parts.length > 1 && concepts.length < parts.length * minIdeasPerChapter) {
      final title = saysNothing(bookTitle) ? mainIdea(concepts, map).name : bookTitle;
      out.add(Topic(key: '$bookId#', bookId: bookId, title: title, ideas: ideas(concepts)));
      continue;
    }
    for (final p in parts) {
      out.add(Topic(key: '$bookId#${p.key}', bookId: bookId, title: shortTopic(p.title), ideas: ideas(p.ideas)));
    }
  }
  return out;
}

final _numbering = RegExp(r'^\s*(?:(?:chapter|part|section|unit|lesson|module)\s+)?(?:\d+(?:\.\d+)*|[ivxlc]+(?=[.:)]))\s*[.:)–—-]*\s+', caseSensitive: false);

/// "Chapter 5. Replication" → "Replication": the number says nothing under a circle.
String shortTopic(String title) {
  final cut = title.replaceFirst(_numbering, '').trim();
  return cut.isEmpty ? title.trim() : cut;
}

/// Circles in the order that helps most: topics under way, then new ones, then finished ones.
List<Topic> ringOrder(List<Topic> topics, {int limit = 12}) {
  bool started(Topic t) => t.done > 0 && t.done < t.total;
  return [
    ...topics.where(started),
    ...topics.where((t) => t.done == 0),
    ...topics.where((t) => t.done == t.total),
  ].take(limit).toList();
}
