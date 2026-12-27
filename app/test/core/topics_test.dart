import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/concept_map.dart';
import 'package:intbook/core/topics.dart';

Concept _c(String book, String key, int unit) => Concept(id: '$book:$key', bookId: book, key: key, name: key, summary: 's', units: [unit]);

ConceptMap _map(List<Concept> cs) => ConceptMap(concepts: {for (final c in cs) c.id: c}, prereqs: const {}, links: const {});

void main() {
  test('a topic per chapter, in reading order, with what was read and what is next', () {
    final topics = buildTopics(
      map: _map([_c('k', 'isr', 5), _c('k', 'leader', 4), _c('k', 'log', 0), _c('k', 'offset', 1)]),
      seen: {'k:leader'},
      passed: {'k:log'},
      chapterOf: {'k:isr': 1, 'k:leader': 1, 'k:log': 0, 'k:offset': 0},
      chapterTitles: {'k#0': 'Chapter 1. Storage', 'k#1': '2 Replication'},
      bookTitles: {'k': 'Kafka'},
    );
    expect(topics.map((t) => (t.title, t.done, t.total, t.next?.name)), [('Storage', 1, 2, 'offset'), ('Replication', 1, 2, 'isr')]);
    expect(topics.last.percent, 0.5);
    expect(topics.last.ideas.map((i) => i.name), ['leader', 'isr']);
  });

  test('a slide deck with a chapter per slide is one topic', () {
    final topics = buildTopics(
      map: _map([for (var i = 0; i < 300; i++) _c('s', 'slide$i', i)]),
      seen: {'s:slide0', 's:slide1', 's:slide2'},
      passed: const {},
      chapterOf: {for (var i = 0; i < 300; i++) 's:slide$i': i},
      chapterTitles: {for (var i = 0; i < 300; i++) 's#$i': 'About pod${'s' * (i % 3)}'},
      bookTitles: {'s': 'Kubernetes slides'},
    );
    expect(topics.map((t) => (t.key, t.title, t.done, t.total)), [('s#', 'Kubernetes slides', 3, 300)]);
  });

  test('books left out (paused) have no topics; a chapter without a title is called by its main idea', () {
    final topics = buildTopics(
      map: _map([_c('k', 'a', 0), _c('k', 'b', 1), _c('p', 'x', 0)]),
      seen: const {},
      passed: const {},
      chapterOf: {'k:a': 3, 'k:b': 3, 'p:x': 0},
      chapterTitles: const {},
      bookTitles: {'k': 'Kafka'},
    );
    expect(topics.single.title, 'a');
  });

  test('shortTopic drops the numbering only', () {
    expect(shortTopic('Chapter 5. Replication'), 'Replication');
    expect(shortTopic('5: Replication'), 'Replication');
    expect(shortTopic('Part IV. Operations'), 'Operations');
    expect(shortTopic('2.3 Leaders and Followers'), 'Leaders and Followers');
    expect(shortTopic('Chapter 7'), 'Chapter 7');
    expect(shortTopic('Civil engineering'), 'Civil engineering');
    expect(shortTopic('Introduction'), 'Introduction');
    expect(shortTopic('3D rendering'), '3D rendering');
    expect(shortTopic('الفصل الأول'), 'الفصل الأول');
  });

  test('circles: under way first, then new, then finished, at most the limit', () {
    Topic t(String title, int done, int total) => buildTopics(
          map: _map([for (var i = 0; i < total; i++) _c(title, 'i$i', i)]),
          seen: {for (var i = 0; i < done; i++) '$title:i$i'},
          passed: const {},
          chapterOf: const {},
          chapterTitles: const {},
          bookTitles: {title: title},
        ).single;
    final all = [t('done', 2, 2), t('new', 0, 2), t('half', 1, 2)];
    expect(ringOrder(all).map((x) => x.bookId), ['half', 'new', 'done']);
    expect(ringOrder(all, limit: 2), hasLength(2));
  });
}
