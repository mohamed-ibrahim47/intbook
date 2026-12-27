import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/chapter_names.dart';
import 'package:intbook/core/concept_map.dart';
import 'package:intbook/core/map_model.dart';
import 'package:intbook/core/topics.dart';

Concept _c(String key, int unit, {String book = 'k'}) =>
    Concept(id: '$book:$key', bookId: book, key: key, name: key, summary: 's', units: [unit]);

/// [ideas] ideas in each of [titles]' chapters, named i0, i1, …
({ConceptMap map, Map<String, int> chapterOf, Map<String, String> titles}) _book(List<String> titles, int ideas, {Map<String, Set<String>> prereqs = const {}}) {
  final cs = [for (var i = 0; i < titles.length * ideas; i++) _c('i$i', i)];
  return (
    map: ConceptMap(concepts: {for (final c in cs) c.id: c}, prereqs: prereqs, links: const {}),
    chapterOf: {for (var i = 0; i < cs.length; i++) cs[i].id: i ~/ ideas},
    titles: {for (var i = 0; i < titles.length; i++) 'k#$i': titles[i]},
  );
}

List<Topic> _topics(({ConceptMap map, Map<String, int> chapterOf, Map<String, String> titles}) b, {String title = 'Deck'}) => buildTopics(
    map: b.map, seen: const {}, passed: const {}, chapterOf: b.chapterOf, chapterTitles: b.titles, bookTitles: {'k': title});

void main() {
  test('titles that say nothing', () {
    for (final t in [
      'img_01', 'IMG-0042', 'img01.jpg', 'image 3', 'Slide 12', 'slide 12 of 30', 'page0007.png', 'Page 3', 'p. 4', 'scan_003.tif', //
      'part0007_split_001.xhtml', 'text00005', 'ch01', 'Chapter 7', 'Chapter One', 'Part II', 'IV.', 'Section 2.3', '12', '001', '- 3 -', '', //
      'untitled', 'Untitled 2', 'DSC_0123', 'DjVu Document', 'abc_001', '3f2b8c1d9e0a47b6a1c2', 'صورة 1', 'الفصل الأول', 'صفحة ٣',
    ]) {
      expect(saysNothing(t), isTrue, reason: '"$t"');
    }
  });

  test('titles that say something, even with numbers and short names', () {
    for (final t in [
      'Replication', '5. Replication', 'Chapter 1. Storage', '2PC', 'UTF-8', 'SHA-256', 'IPv6', 'HTTP2', 'OAuth 2 in Action', 'Base64', 'X.509', //
      'V8', 'Images', 'Volumes', 'Index', 'Document', 'C++', 'I/O', 'Image processing', 'Part 1 First steps', 'Node.js', 'CD', '3D rendering', //
      '01_introduction.pdf', 'Cover', 'Civil engineering', 'النسخ المتماثل', 'Phase 2 commit',
    ]) {
      expect(saysNothing(t), isFalse, reason: '"$t"');
    }
  });

  test('a readable title loses what only the computer needed', () {
    expect(readable('Microsoft Word - Core J2EE Patterns.doc'), 'Core J2EE Patterns');
    expect(readable('01_getting_started.pdf'), '01 getting started');
    expect(readable('Chapter\u00a07.\u00a0Heap\rMemory'), 'Chapter 7. Heap Memory');
    expect(readable('foreword\x00\x00\x00'), 'foreword');
    expect(readable('replica.lag.time.max.ms'), 'replica.lag.time.max.ms');
    expect(readable('Using my_table well'), 'Using my_table well');
    expect(readable('Node.js'), 'Node.js');
  });

  test('a place in an EPUB leaves out a file name; page numbers stay', () {
    expect(place('p. 112'), 'p. 112');
    expect(place('§ Replication › Leaders'), '§ Replication › Leaders');
    expect(place('§ img_01 › Leaders'), '§ Leaders');
    expect(place('§ img_01'), '');
    expect(place(''), '');
  });

  group('circles', () {
    test('image names: neighbours join, named by the idea the others build on', () {
      final b = _book([for (var i = 1; i <= 8; i++) 'img_0$i'], 3, prereqs: {
        'k:i4': {'k:i2'},
        'k:i5': {'k:i2', 'k:i0'},
        'k:i20': {'k:i19', 'k:i2'},
      });
      final t = _topics(b);
      expect(t.map((t) => (t.key, t.title, t.total)), [('k#0', 'i2', 9), ('k#3', 'i9', 9), ('k#6', 'i19', 6)]);
      expect(t.expand((t) => t.ideas).map((i) => i.id).toSet(), hasLength(24)); // nothing lost, nothing twice
    });

    test('a group keeps its name and key while the rest of the book is still being mapped', () {
      final names = [for (var i = 1; i <= 9; i++) 'img_0$i'];
      final early = _topics(_book(names.take(5).toList(), 3)), later = _topics(_book(names, 3));
      expect(later.first.title, early.first.title);
      expect(later.map((t) => t.key).take(2), early.map((t) => t.key));
    });

    test('real chapters stay as they are, next to nameless ones', () {
      final t = _topics(_book(['img_01', 'Chapter 1. Storage', 'Replication', 'Chapter 3', 'Chapter 4'], 5));
      expect(t.map((t) => (t.key, t.title, t.total)), [('k#0', 'i0', 5), ('k#1', 'Storage', 5), ('k#2', 'Replication', 5), ('k#3', 'i15', 10)]);
    });

    test('file names that do say something are cleaned', () {
      expect(_topics(_book(['01_getting_started.pdf', '02_data_types.pdf'], 3)).map((t) => t.title), ['getting started', 'data types']);
    });

    test('named slides with one idea each are the book; its own file name gives way to an idea', () {
      final b = _book([for (var i = 0; i < 20; i++) 'About thing$i'.replaceAll(RegExp(r'\d'), '')], 1);
      expect(_topics(b, title: 'Kubernetes').single.title, 'Kubernetes');
      expect(_topics(b, title: 'scan_001').single.title, 'i0');
    });

    test('none is ever called by a name that says nothing', () {
      for (final names in [
        [for (var i = 0; i < 30; i++) 'Slide $i'],
        [for (var i = 0; i < 4; i++) 'Part ${i + 1}'],
        ['img_01', 'Intro', 'img_03'],
      ]) {
        for (final ideas in [1, 2, 9]) {
          for (final t in _topics(_book(names, ideas))) {
            expect(saysNothing(t.title) && !t.title.startsWith('i'), isFalse, reason: '${t.title} from $names');
          }
        }
      }
    });
  });

  test('the learning path uses the same names', () {
    final b = _book(['img_01', 'img_02', 'img_03', '5. Replication'], 4);
    final m = MapModel.build(map: b.map, seen: {'k:i0'}, passed: const {}, chapterOf: b.chapterOf, chapterTitles: b.titles);
    expect(m.path.map((t) => (t.title, t.steps.length)), [('i0', 8), ('i8', 4), ('5. Replication', 4)]);
    expect(m.path.first.percent, closeTo(1 / 8, 1e-9));
  });
}
