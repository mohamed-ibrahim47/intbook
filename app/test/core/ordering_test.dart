import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/concept_map.dart';
import 'package:intbook/core/ordering.dart';

Concept c(String book, String key, int firstUnit) =>
    Concept(id: '$book:$key', bookId: book, key: key, name: key, summary: '', units: [firstUnit]);

ConceptMap mapOf(List<Concept> cs, [Map<String, Set<String>> prereqs = const {}]) =>
    ConceptMap(concepts: {for (final x in cs) x.id: x}, prereqs: prereqs);

List<String> ids(List<Concept> cs) => [for (final x in cs) x.id];

void main() {
  alsoKnownTests();
  test('prerequisites come first', () {
    final m = mapOf([c('k', 'b', 0), c('k', 'a', 5)], {
      'k:b': {'k:a'}
    });
    expect(ids(nextConcepts(m, {}, count: 1)), ['k:a']);
    expect(ids(nextConcepts(m, {'k:a'}, count: 1)), ['k:b']);
  });

  test('ready concepts from two books alternate', () {
    final m = mapOf([c('k', 'k1', 0), c('k', 'k2', 1), c('k', 'k3', 2), c('d', 'd1', 0), c('d', 'd2', 1)]);
    expect(ids(nextConcepts(m, {}, count: 4)), ['d:d1', 'k:k1', 'd:d2', 'k:k2']);
  });

  test('within a book, earlier first unit comes first', () {
    final m = mapOf([c('k', 'late', 40), c('k', 'early', 3), c('k', 'mid', 12)]);
    expect(ids(nextConcepts(m, {}, count: 3)), ['k:early', 'k:mid', 'k:late']);
  });

  test('seen and paused-book concepts are never returned', () {
    final m = mapOf([c('k', 'a', 0), c('k', 'b', 1), c('d', 'x', 0)]);
    expect(ids(nextConcepts(m, {'k:a'}, count: 5, pausedBooks: {'d'})), ['k:b']);
  });

  test('cycle still yields a next concept', () {
    final m = mapOf([c('k', 'a', 7), c('k', 'b', 2)], {
      'k:a': {'k:b'},
      'k:b': {'k:a'},
    });
    expect(ids(nextConcepts(m, {}, count: 1)), ['k:b']);
  });

  test('count larger than available returns all unseen (ready first, then blocked by fewest unseen prereqs)', () {
    final m = mapOf([c('k', 'a', 0), c('k', 'b', 1), c('k', 'c', 2)], {
      'k:b': {'k:a'},
      'k:c': {'k:a', 'k:b'},
    });
    expect(ids(nextConcepts(m, {}, count: 10)), ['k:a', 'k:b', 'k:c']);
  });

  test('a prerequisite missing from the map does not block', () {
    final m = mapOf([c('k', 'a', 0)], {
      'k:a': {'k:gone'}
    });
    expect(ids(nextConcepts(m, {}, count: 1)), ['k:a']);
  });
}

void alsoKnownTests() {
  test('alsoKnown satisfies prerequisites without hiding the concept', () {
    // k:b comes first in its book but needs k:a; knowing k:a (from another book) unblocks it.
    final m = mapOf([c('k', 'a', 5), c('k', 'b', 0), c('d', 'a', 0)], {
      'k:b': {'k:a'}
    });
    expect(ids(nextConcepts(m, {}, count: 2)), ['d:a', 'k:a']);
    expect(ids(nextConcepts(m, {}, count: 2, alsoKnown: {'k:a'})), ['d:a', 'k:b']);
    expect(ids(nextConcepts(m, {}, count: 3, alsoKnown: {'k:a'})), ['d:a', 'k:b', 'k:a']);
  });
}
