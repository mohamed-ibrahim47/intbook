import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/feed_filler.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_provider.dart';
import 'feed_filler_test.dart' show book, item, items;

final prompts = Prompts.fromStrings(
  {'map_chapter': 'M', 'write_posts': 'W', 'match_books': 'X', 'write_history': 'H'},
  {'map_chapter': {}, 'write_posts': {}, 'match_books': {}, 'write_history': {}},
);

String history(List<String> ids) => jsonEncode({
      'items': [
        for (final id in ids) {'concept': id, 'title': 't', 'body': 'b'}
      ]
    });

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await repo.saveBook(book('k', 3), filePath: 'k');
    await repo.saveChapterConcepts('k', 0, [
      for (var i = 0; i < 3; i++) RawConcept(name: 'c$i', summary: 's', prerequisites: const [], units: [i])
    ]);
    await repo.setBookStatus('k', 'ready');
    await repo.setSetting('matched:k', 'x');
  });
  tearDown(() => repo.db.close());

  FeedFiller filler(FakeProvider p) => FeedFiller(provider: p, prompts: prompts, repo: repo, target: 2, reelTarget: 0);

  test('history mode off: no history requests', () async {
    final fake = FakeProvider({'write_posts': [items([item('k:c0', 0), item('k:c1', 1)])]});
    await filler(fake).fill();
    expect(fake.requests.map((r) => r.task), ['write_posts']);
  });

  test('history mode on: history only for concepts that have a teaching post, once each', () async {
    await repo.setSetting('history', '1');
    final fake = FakeProvider({
      'write_posts': [items([item('k:c0', 0), item('k:c1', 1)])],
      'write_history': [history(['k:c0', 'k:c1'])],
    });
    await filler(fake).fill();
    expect(fake.requests.map((r) => r.task), ['write_posts', 'write_history']);
    expect(fake.requests[1].user, contains('- k:c0 |'));
    expect(fake.requests[1].user, isNot(contains('- k:c2 |')));
    expect(await repo.countReady(const [PostKind.history]), 2);

    final again = FakeProvider({});
    await filler(again).fill();
    expect(again.requests, isEmpty);
  });

  test('history runs even when the feed is already full', () async {
    final fake = FakeProvider({'write_posts': [items([item('k:c0', 0), item('k:c1', 1)])]});
    await filler(fake).fill();
    await repo.setSetting('history', '1');
    final later = FakeProvider({'write_history': [history(['k:c0', 'k:c1'])]});
    await filler(later).fill();
    expect(later.requests.map((r) => r.task), ['write_history']);
  });
}
