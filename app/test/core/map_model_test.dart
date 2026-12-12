import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/concept_map.dart';
import 'package:intbook/core/map_model.dart';

Concept c(String book, String key, int unit) =>
    Concept(id: '$book:$key', bookId: book, key: key, name: key, summary: '', units: [unit]);

ConceptMap kafkaAndDdia() => ConceptMap(
      concepts: {
        for (final x in [c('k', 'log', 0), c('k', 'leader', 2), c('k', 'isr', 3), c('k', 'unclean', 9), c('d', 'replication', 1)]) x.id: x
      },
      prereqs: {
        'k:leader': {'k:log'},
        'k:isr': {'k:leader'},
        'k:unclean': {'k:isr'},
      },
      links: {
        'k:leader': {'d:replication'},
        'd:replication': {'k:leader'},
      },
    );

MapModel build(ConceptMap map, {Set<String> seen = const {}, Set<String> passed = const {}, String? book, Set<String> paused = const {}}) =>
    MapModel.build(
      map: map,
      seen: seen,
      passed: passed,
      chapterOf: const {'k:log': 0, 'k:leader': 0, 'k:isr': 0, 'k:unclean': 1, 'd:replication': 0},
      chapterTitles: const {'k#0': '6. Kafka internals', 'k#1': '7. Reliability', 'd#0': '5. Replication'},
      book: book,
      pausedBooks: paused,
    );

void main() {
  test('states, next and the "in 2 books" marker', () {
    final m = build(kafkaAndDdia(), seen: {'k:log', 'k:leader', 'd:replication'}, passed: {'k:log'});
    final byId = {for (final n in m.nodes) n.id: n};
    expect(byId['k:log']!.state, ConceptState.passed);
    expect(byId['k:leader']!.state, ConceptState.seen);
    expect(byId['k:isr']!.state, ConceptState.notSeen);
    expect(m.nextId, 'k:isr');
    expect(byId['k:isr']!.next, isTrue);
    expect(byId['k:leader']!.inOtherBook, isTrue);
    expect(byId['k:log']!.inOtherBook, isFalse);
  });

  test('a paused book never holds next', () {
    final m = build(kafkaAndDdia(), seen: {'k:log', 'k:leader'}, paused: {'d'});
    expect(m.nextId, 'k:isr');
    expect(m.nodes.map((n) => n.id), contains('d:replication'));
  });

  test('prerequisites sit in earlier columns; edges run prerequisite → concept', () {
    final m = build(kafkaAndDdia());
    final byId = {for (final n in m.nodes) n.id: n};
    expect(byId['k:log']!.col, lessThan(byId['k:leader']!.col));
    expect(byId['k:leader']!.col, lessThan(byId['k:isr']!.col));
    expect(m.edges.map((e) => (e.from, e.to)), containsAll([('k:log', 'k:leader'), ('k:isr', 'k:unclean')]));
  });

  test('filtering by book keeps only its nodes and edges, and its own next', () {
    final m = build(kafkaAndDdia(), seen: {'k:log'}, book: 'd');
    expect(m.nodes.map((n) => n.id), ['d:replication']);
    expect(m.edges, isEmpty);
    expect(m.nextId, 'd:replication');
  });

  test('200 nodes: no two share a cell, columns at most 12 tall', () {
    final concepts = {for (var i = 0; i < 200; i++) 'b:n$i': c('b', 'n$i', i)};
    final prereqs = {for (var i = 1; i < 200; i += 3) 'b:n$i': {'b:n${i - 1}'}};
    final m = MapModel.build(map: ConceptMap(concepts: concepts, prereqs: prereqs), seen: const {}, passed: const {}, chapterOf: const {}, chapterTitles: const {});
    final cells = {for (final n in m.nodes) (n.col, n.row)};
    expect(cells, hasLength(200));
    expect(m.nodes.map((n) => n.row).reduce((a, b) => a > b ? a : b), lessThan(maxColumnRows));
    expect(m.columns, greaterThan(1));
  });

  test('a prerequisite cycle terminates', () {
    final map = ConceptMap(concepts: {for (final k in ['a', 'b', 'c']) 'x:$k': c('x', k, 0)}, prereqs: {
      'x:a': {'x:c'},
      'x:b': {'x:a'},
      'x:c': {'x:b'},
    });
    expect(MapModel.build(map: map, seen: const {}, passed: const {}, chapterOf: const {}, chapterTitles: const {}).nodes, hasLength(3));
  });

  test('learning path: topics by book and chapter, steps by first unit, percent of seen or passed', () {
    final m = build(kafkaAndDdia(), seen: {'k:log', 'k:leader'}, passed: {'k:log'});
    expect(m.path.map((t) => t.title), ['5. Replication', '6. Kafka internals', '7. Reliability']);
    final internals = m.path[1];
    expect(internals.steps.map((s) => s.id), ['k:log', 'k:leader', 'k:isr']);
    expect(internals.percent, closeTo(2 / 3, 1e-9));
    expect(m.path[2].percent, 0);
  });

  test('a concept with no known chapter lands in an "Other" topic', () {
    final m = MapModel.build(
        map: ConceptMap(concepts: {'z:q': c('z', 'q', 5)}, prereqs: const {}), seen: const {}, passed: const {}, chapterOf: const {}, chapterTitles: const {});
    expect(m.path.single.title, 'Other');
  });
}
