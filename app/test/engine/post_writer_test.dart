import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/concept_map.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/post_writer.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:intbook/engine/provider.dart';
import 'package:intbook/import/extracted_book.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_provider.dart';

const texts = [
  'Preface text that teaches nothing in particular.',
  'One replica is designated the leader and all writes go to the leader first.',
  'The leader writes the new data to its local storage before anything else.',
  'Followers take the log from the leader and apply the writes in the same order.',
  'Unrelated words about something else entirely here.',
  'The replication log is an append-only sequence of every write to the database.',
];

ExtractedBook book() => ExtractedBook(
      bookId: 'k',
      title: 'Kafka Guide',
      format: 'pdf',
      units: [for (var i = 0; i < texts.length; i++) TextUnit(bookId: 'k', index: i, chapter: 0, label: 'p. ${i + 10}', text: texts[i])],
      chapters: [Chapter(index: 0, title: 'Replication', firstUnit: 0, lastUnit: texts.length - 1)],
    );

final prompts = Prompts.fromStrings({'write_posts': 'SYS'}, {'write_posts': {}});

Map<String, Object?> cite(int unit, String quote) => {'unit': unit, 'quote': quote};

Map<String, Object?> item(String concept, int unit, String quote, {bool reel = false, String kind = 'text'}) => {
      'concept': concept,
      'post': {
        'kind': kind,
        'title': 'About $concept',
        'body': 'Body for $concept',
        if (kind == 'carousel')
          'slides': [
            {'caption': 'one', 'diagram': {'nodes': [{'id': 'a', 'label': 'A'}], 'edges': []}},
            {'caption': 'two'}
          ],
        'citations': [cite(unit, quote)],
      },
      'quiz': {
        'question': 'Q?',
        'options': ['a', 'b', 'c'],
        'answer': 1,
        'explanation': 'because',
        'citations': [cite(unit, quote)],
      },
      if (reel)
        'reel': {
          'title': 'Reel',
          'scenes': [
            {'caption': 'c1', 'narration': 'n1'}
          ],
          'citations': [cite(unit, quote)],
        },
    };

String answer(List<Map<String, Object?>> items) => jsonEncode({'items': items});

const leaderQuote = 'all writes go to the leader first';
const followerQuote = 'apply the writes in the same order';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late ConceptMap map;

  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await repo.saveBook(book(), filePath: 'x');
    await repo.saveChapterConcepts('k', 0, const [
      RawConcept(name: 'Leader', summary: 'the node taking writes', prerequisites: [], units: [1, 2]),
      RawConcept(name: 'Follower', summary: 'copies the leader', prerequisites: [], units: [3]),
      RawConcept(name: 'Replication log', summary: 'the ordered writes', prerequisites: [], units: [5]),
    ]);
    map = await repo.loadMap();
  });
  tearDown(() => repo.db.close());

  PostWriter writer(FakeProvider p) =>
      PostWriter(provider: p, prompts: prompts, repo: repo, now: () => DateTime.utc(2026, 12, 11, 10));
  WriteJob job(String id, {bool reel = false, String? seen}) =>
      WriteJob(concept: map.concepts[id]!, reel: reel, seenElsewhere: seen == null ? null : map.concepts[seen]);

  test('happy path: a post and a quiz per concept (plus a reel when asked), cited and stored', () async {
    final fake = FakeProvider({
      'write_posts': [
        answer([
          item('k:leader', 1, leaderQuote, reel: true, kind: 'carousel'),
          item('k:follower', 3, followerQuote),
        ])
      ]
    });
    final r = await writer(fake).write([job('k:leader', reel: true), job('k:follower')]);
    expect(r.dropped, isEmpty);
    expect(r.posts.map((p) => (p.conceptId, p.kind)).toList(), [
      ('k:leader', PostKind.carousel),
      ('k:leader', PostKind.quiz),
      ('k:leader', PostKind.reel),
      ('k:follower', PostKind.text),
      ('k:follower', PostKind.quiz),
    ]);
    final first = r.posts.first;
    expect(first.bookId, 'k');
    expect(first.citations.single, const Citation(bookId: 'k', unit: 1, quote: leaderQuote));
    expect(first.slides, hasLength(2));
    expect(first.slides.first.diagram!.nodes.single.label, 'A');
    expect(await repo.countReady(const [PostKind.text, PostKind.carousel]), 2);
    expect(await repo.countReady(const [PostKind.reel]), 1);
    expect(await repo.conceptsWithPosts(), {'k:leader', 'k:follower'});
    final req = fake.requests.single;
    expect((req.task, req.tier, req.system), ('write_posts', ModelTier.writer, 'SYS'));
  });

  test('message lists the concepts and carries only their units, in marker format', () async {
    final fake = FakeProvider({'write_posts': [answer([item('k:follower', 3, followerQuote)])]});
    await writer(fake).write([job('k:follower', seen: 'k:leader')]);
    final user = fake.requests.single.user;
    expect(user, contains('- k:follower | Follower | copies the leader | units: 3 | reel: no | seen before: Leader'));
    expect(user, contains('<<unit 3 | p. 13>>'));
    expect(user, isNot(contains('<<unit 1 |')));
    expect(user, isNot(contains('<<unit 4 |')));
  });

  test('an item for a concept that was not asked for is ignored', () async {
    final fake = FakeProvider({
      'write_posts': [answer([item('k:follower', 3, followerQuote), item('k:replication log', 5, 'append-only sequence of every write')])]
    });
    final r = await writer(fake).write([job('k:follower')]);
    expect(r.posts.map((p) => p.conceptId).toSet(), {'k:follower'});
  });

  test('a citation outside the concept units fails the gate, the retry fixes it', () async {
    final fake = FakeProvider({
      'write_posts': [
        answer([item('k:follower', 1, leaderQuote)]), // real quote, wrong concept unit
        answer([item('k:follower', 3, followerQuote)]),
      ]
    });
    final r = await writer(fake).write([job('k:follower')]);
    expect(fake.requests, hasLength(2));
    expect(fake.requests[1].user, contains('character for character'));
    expect(r.posts.where((p) => p.kind == PostKind.text).single.citations.single.unit, 3);
  });

  test('a wrong quote fails twice: dropped after exactly 2 requests, others kept', () async {
    final fake = FakeProvider({
      'write_posts': [
        answer([item('k:leader', 1, 'the leader is elected by a vote of all'), item('k:follower', 3, followerQuote)]),
        answer([item('k:leader', 1, 'the leader is still not quoted right here')]),
      ]
    });
    final r = await writer(fake).write([job('k:leader'), job('k:follower')]);
    expect(fake.requests, hasLength(2));
    expect(fake.requests[1].user, isNot(contains('- k:follower |')));
    expect(r.dropped, ['k:leader']);
    expect(r.posts.map((p) => p.conceptId).toSet(), {'k:follower'});
    expect(await repo.conceptsWithPosts(), {'k:follower'});
  });

  test('a quote running into the next unit (page break) passes', () async {
    final fake = FakeProvider({
      'write_posts': [answer([item('k:leader', 2, 'before anything else. Followers take the log')])]
    });
    final r = await writer(fake).write([job('k:leader')]);
    expect(r.dropped, isEmpty);
  });

  test('a missing reel is asked for once more, then the lesson is kept without it', () async {
    final fake = FakeProvider({
      'write_posts': [answer([item('k:leader', 1, leaderQuote)]), answer([item('k:leader', 1, leaderQuote)])]
    });
    final r = await writer(fake).write([job('k:leader', reel: true)]);
    expect(r.dropped, isEmpty);
    expect([for (final p in r.posts) p.kind], [PostKind.text, PostKind.quiz]);
    expect(fake.requests, hasLength(2));
  });

  test('a concept seen in another book gets an adds text post and no reel', () async {
    final fake = FakeProvider({
      'write_posts': [answer([item('k:follower', 3, followerQuote, reel: true, kind: 'carousel')])]
    });
    final r = await writer(fake).write([job('k:follower', seen: 'k:leader')]);
    final main = r.posts.firstWhere((p) => p.kind != PostKind.quiz);
    expect(main.kind, PostKind.text);
    expect(main.adds, isTrue);
    expect(r.posts.where((p) => p.kind == PostKind.reel), isEmpty);
  });

  test('the message stays within 60,000 characters for concepts with long units', () async {
    final big = ExtractedBook(
      bookId: 'b',
      title: 'Big',
      format: 'pdf',
      units: [for (var i = 0; i < 20; i++) TextUnit(bookId: 'b', index: i, chapter: 0, label: 'p. $i', text: 'w' * 9000)],
      chapters: const [Chapter(index: 0, title: 'C', firstUnit: 0, lastUnit: 19)],
    );
    await repo.saveBook(big, filePath: 'b');
    await repo.saveChapterConcepts('b', 0, [
      RawConcept(name: 'One', summary: 's', prerequisites: const [], units: [for (var i = 0; i < 10; i++) i]),
      RawConcept(name: 'Two', summary: 's', prerequisites: const [], units: [for (var i = 10; i < 20; i++) i]),
    ]);
    final m = await repo.loadMap();
    final fake = FakeProvider({'write_posts': ['{"items":[]}', '{"items":[]}']});
    await PostWriter(provider: fake, prompts: prompts, repo: repo)
        .write([WriteJob(concept: m.concepts['b:one']!), WriteJob(concept: m.concepts['b:two']!)]);
    expect(fake.requests.first.user.length, lessThanOrEqualTo(60000));
    expect(fake.requests.first.user, contains('<<unit 10 |'));
  });
}

