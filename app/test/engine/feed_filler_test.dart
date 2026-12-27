import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/feed_filler.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:intbook/import/extracted_book.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_provider.dart';

/// Unit i of every test book says "fact number i is about the topic at hand".
String fact(int i) => 'fact number $i is about the topic at hand';

ExtractedBook book(String id, int units) => ExtractedBook(
      bookId: id,
      title: 'Book $id',
      format: 'pdf',
      units: [for (var i = 0; i < units; i++) TextUnit(bookId: id, index: i, chapter: 0, label: 'p. $i', text: '${fact(i)}.')],
      chapters: [Chapter(index: 0, title: '1. Only', firstUnit: 0, lastUnit: units - 1)],
    );

Map<String, Object?> cite(int u) => {'unit': u, 'quote': fact(u)};

/// A passing item for concept [id] whose only unit is [u].
Map<String, Object?> item(String id, int u, {bool reel = false}) => {
      'concept': id,
      'post': {'kind': 'text', 'title': id, 'body': 'b', 'citations': [cite(u)]},
      'quiz': {'question': 'q', 'options': ['a', 'b'], 'answer': 0, 'explanation': 'e', 'citations': [cite(u)]},
      if (reel)
        'reel': {
          'title': 'r',
          'scenes': [
            {'caption': 'c', 'narration': 'n'}
          ],
          'citations': [cite(u)]
        },
    };

String items(List<Map<String, Object?>> xs) => jsonEncode({'items': xs});
String mapAnswer(List<(String, int, List<String>)> cs) => jsonEncode({
      'concepts': [
        for (final (n, u, p) in cs) {'name': n, 'summary': '$n s', 'prerequisites': p, 'units': [u]}
      ]
    });

final prompts = Prompts.fromStrings(
  {'map_chapter': 'M', 'write_posts': 'W', 'match_books': 'X'},
  {'map_chapter': {}, 'write_posts': {}, 'match_books': {}},
);

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  setUp(() async => repo = Repository(await openIntbookDb(inMemoryDatabasePath)));
  tearDown(() => repo.db.close());

  FeedFiller filler(FakeProvider p, {int target = 20, int reels = 0}) =>
      FeedFiller(provider: p, prompts: prompts, repo: repo, target: target, reelTarget: reels);

  /// A mapped, matched book with one concept per unit: c0 .. c{n-1}.
  Future<void> readyBook(String id, int n) async {
    await repo.saveBook(book(id, n), filePath: id);
    await repo.saveChapterConcepts(id, 0, [
      for (var i = 0; i < n; i++) RawConcept(name: 'c$i', summary: 's', prerequisites: const [], units: [i])
    ]);
    await repo.setBookStatus(id, 'ready');
    await repo.setSetting('matched:$id', 'x');
  }

  test('maps a new book first, then writes posts in prerequisite order up to the target', () async {
    await repo.saveBook(book('k', 3), filePath: 'k');
    final fake = FakeProvider({
      'map_chapter': [mapAnswer([('Alpha', 0, []), ('Beta', 1, ['Alpha']), ('Gamma', 2, [])])],
      'write_posts': [items([item('k:alpha', 0), item('k:gamma', 2)])],
    });
    final r = await filler(fake, target: 2).fill();
    expect(fake.requests.map((q) => q.task), ['map_chapter', 'write_posts']);
    expect(fake.requests[1].user, contains('- k:alpha |'));
    expect(fake.requests[1].user, contains('- k:gamma |'));
    expect(fake.requests[1].user, isNot(contains('- k:beta |')));
    expect(r.written, 2);
    expect(r.waitingUntil, isNull);
    expect(await repo.countReady(const [PostKind.text, PostKind.carousel]), 2);
  });

  test('nothing to do makes no requests', () async {
    await readyBook('k', 2);
    final fake = FakeProvider({'write_posts': [items([item('k:c0', 0), item('k:c1', 1)])]});
    await filler(fake, target: 2).fill();
    final again = FakeProvider({});
    final r = await filler(again, target: 2).fill();
    expect(again.requests, isEmpty);
    expect(r.written, 0);
  });

  test('planned concepts count as known, so the next fill moves on to their dependents', () async {
    await repo.saveBook(book('k', 2), filePath: 'k');
    final fake = FakeProvider({
      'map_chapter': [mapAnswer([('Alpha', 0, []), ('Beta', 1, ['Alpha'])])],
      'write_posts': [items([item('k:alpha', 0)]), items([item('k:beta', 1)])],
    });
    await filler(fake, target: 1).fill();
    await repo.markPostSeen((await repo.readyPosts(kinds: const [PostKind.text])).single.id);
    await filler(fake, target: 1).fill();
    expect(fake.requests.last.user, contains('- k:beta |'));
  });

  test('paused books are neither mapped nor written for', () async {
    await repo.saveBook(book('p', 2), filePath: 'p');
    await repo.setPaused('p', true);
    await readyBook('k', 1);
    final fake = FakeProvider({'write_posts': [items([item('k:c0', 0)])]});
    await filler(fake, target: 5).fill();
    expect(fake.requests.map((q) => q.task), ['write_posts']);
    expect(await repo.bookStatus('p'), 'importing');
  });

  test('quota running out mid-fill keeps the posts already written; the next fill continues', () async {
    await readyBook('k', 6);
    final t = DateTime.utc(2026, 12, 12, 8);
    final first = FakeProvider({
      'write_posts': [items([item('k:c0', 0)]), items([item('k:c1', 1)])] // the two small first requests
    }, quotaOnCall: 3, quotaResetsAt: t);
    final r = await filler(first, target: 6).fill();
    expect(r.waitingUntil, t);
    expect(r.written, 2);
    expect(await repo.countReady(const [PostKind.text]), 2);

    final second = FakeProvider({'write_posts': [items([for (var i = 2; i < 6; i++) item('k:c$i', i)])]});
    final r2 = await filler(second, target: 6).fill();
    expect(second.requests.single.user, contains('- k:c5 |'));
    expect(r2.written, 4);
  });

  test('a concept linked to one already seen in another book becomes an adds job', () async {
    await readyBook('k', 1);
    await readyBook('d', 1);
    await repo.linkConcepts('k:c0', 'd:c0');
    // Books take turns in id order, so d:c0 is planned first.
    final seed = FakeProvider({'write_posts': [items([item('d:c0', 0)])]});
    await filler(seed, target: 1).fill();
    await repo.markPostSeen((await repo.readyPosts(kinds: const [PostKind.text])).single.id);

    final fake = FakeProvider({'write_posts': [items([item('k:c0', 0)])]});
    await filler(fake, target: 1).fill();
    expect(fake.requests.single.user, contains('- k:c0 |'));
    expect(fake.requests.single.user, contains('seen before: c0 (Book d)'));
    expect((await repo.readyPosts(kinds: const [PostKind.text])).single.adds, isTrue);
  });

  test('reels are asked for while fewer than reelTarget are ready', () async {
    await readyBook('k', 2);
    final fake = FakeProvider({'write_posts': [items([item('k:c0', 0, reel: true), item('k:c1', 1)])]});
    await filler(fake, target: 2, reels: 1).fill();
    expect(fake.requests.single.user, contains('- k:c0 | c0 | s | units: 0 | reel: yes'));
    expect(fake.requests.single.user, contains('- k:c1 | c1 | s | units: 1 | reel: no'));
    expect(await repo.countReady(const [PostKind.reel]), 1);
  });

  test('a dropped concept is not retried on the next fill', () async {
    await readyBook('k', 1);
    final bad = {'concept': 'k:c0', 'post': {'kind': 'text', 'title': 't', 'body': 'b', 'citations': [{'unit': 0, 'quote': 'this quote is not in the book at all'}]},
      'quiz': {'question': 'q', 'options': ['a', 'b'], 'answer': 0, 'explanation': 'e', 'citations': [cite(0)]}};
    final fake = FakeProvider({'write_posts': [items([bad]), items([bad])]});
    final r = await filler(fake, target: 1).fill();
    expect(r.dropped, 1);
    final again = FakeProvider({});
    await filler(again, target: 1).fill();
    expect(again.requests, isEmpty);
  });

  test('cross-book matching runs once for a ready book when another book has concepts', () async {
    await readyBook('k', 1);
    await repo.saveBook(book('d', 1), filePath: 'd');
    final fake = FakeProvider({
      'map_chapter': [mapAnswer([('Thing', 0, [])])],
      'match_books': ['{"links":[]}'],
      'write_posts': [items([item('d:thing', 0), item('k:c0', 0)]), items([item('k:c0', 0)]), items([item('d:thing', 0)])],
    });
    await filler(fake, target: 2).fill();
    expect(fake.requests.map((q) => q.task).take(2), ['map_chapter', 'match_books']);
    expect(await repo.setting('matched:d'), isNotNull);
  });
}

