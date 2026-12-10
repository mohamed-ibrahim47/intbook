import 'concept_map.dart';

/// What to teach next (design §5.3): unseen concepts whose prerequisites are all seen, earliest
/// in its book first, alternating between books (in book-id order). When fewer than [count] are
/// ready, the rest are filled with blocked concepts ordered by (unseen prerequisites, first unit),
/// which also breaks prerequisite cycles. Prerequisites missing from the map never block.
/// [alsoKnown] counts as seen for prerequisites only (e.g. concepts linked to ones seen in another
/// book, or concepts already queued as posts) without removing them from the candidates.
List<Concept> nextConcepts(
  ConceptMap map,
  Set<String> seen, {
  required int count,
  Set<String> pausedBooks = const {},
  Set<String> alsoKnown = const {},
}) {
  final candidates =
      map.concepts.values.where((c) => !seen.contains(c.id) && !pausedBooks.contains(c.bookId)).toList();
  int unseenPrereqs(Concept c) =>
      map.prereqsOf(c.id).where((p) => map.concepts.containsKey(p) && !seen.contains(p) && !alsoKnown.contains(p)).length;

  final readyByBook = <String, List<Concept>>{};
  final blocked = <Concept>[];
  for (final c in candidates) {
    if (unseenPrereqs(c) == 0) {
      (readyByBook[c.bookId] ??= []).add(c);
    } else {
      blocked.add(c);
    }
  }
  for (final list in readyByBook.values) {
    list.sort(_byFirstUnit);
  }

  final out = <Concept>[];
  final books = readyByBook.keys.toList()..sort();
  for (var round = 0; out.length < count; round++) {
    var added = false;
    for (final b in books) {
      final list = readyByBook[b]!;
      if (round < list.length && out.length < count) {
        out.add(list[round]);
        added = true;
      }
    }
    if (!added) break;
  }

  blocked.sort((a, b) {
    final d = unseenPrereqs(a).compareTo(unseenPrereqs(b));
    return d != 0 ? d : _byFirstUnit(a, b);
  });
  for (final c in blocked) {
    if (out.length >= count) break;
    out.add(c);
  }
  return out;
}

int _byFirstUnit(Concept a, Concept b) {
  final d = a.firstUnit.compareTo(b.firstUnit);
  return d != 0 ? d : a.id.compareTo(b.id);
}
