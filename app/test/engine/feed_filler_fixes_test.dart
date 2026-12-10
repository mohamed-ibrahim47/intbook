import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/feed_filler.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../support/fake_provider.dart';

import 'feed_filler_test.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  setUp(() async => repo = Repository(await openIntbookDb(inMemoryDatabasePath)));
  tearDown(() => repo.db.close());

  FeedFiller filler(FakeProvider p, {int target = 20, int reels = 0}) =>
      FeedFiller(provider: p, prompts: prompts, repo: repo, target: target, reelTarget: reels);
  Future<void> readyBook(String id, int n) async {
    await repo.saveBook(book(id, n), filePath: id);
    await repo.saveChapterConcepts(id, 0, [
      for (var i = 0; i < n; i++) RawConcept(name: 'c$i', summary: 's', prerequisites: const [], units: [i])
    ]);
    await repo.setBookStatus(id, 'ready');
    await repo.setSetting('matched:$id', 'x');
  }

  test('I1: two linked concepts planned in one fill: the second waits, then becomes an adds post', () async {
    await readyBook('k', 1);
    await readyBook('d', 1);
    await repo.linkConcepts('k:c0', 'd:c0');
    final fake = FakeProvider({'write_posts': [items([item('d:c0', 0)]), items([item('k:c0', 0)])]});
    await filler(fake, target: 2).fill();
    expect(fake.requests, hasLength(1));
    expect(fake.requests.single.user, isNot(contains('- k:c0 |')));
    await filler(fake, target: 2).fill();
    expect(fake.requests.last.user, contains('- k:c0 |'));
    expect(fake.requests.last.user, contains('seen before: c0 (Book d)'));
  });

  test('I2: map waiting for quota still lets ready books get posts', () async {
    await readyBook('k', 1);
    await repo.saveBook(book('m', 1), filePath: 'm');
    final t = DateTime.utc(2026, 12, 12, 8);
    final fake = FakeProvider({'write_posts': [items([item('k:c0', 0)])]}, quotaOnCall: 1, quotaResetsAt: t);
    final r = await filler(fake, target: 2).fill();
    expect(fake.requests.map((q) => q.task), ['map_chapter', 'write_posts']);
    expect(r.written, 1);
    expect(r.waitingUntil, t);
    expect(r.mappingBooks, ['m']);
  });

  test('I4: a concept whose writes keep failing is dropped after 3 fills', () async {
    await readyBook('k', 1);
    final fake = FakeProvider({'write_posts': List.filled(6, 'not json')});
    for (var i = 0; i < 3; i++) {
      final r = await filler(fake, target: 1).fill();
      expect(r.errors, isNotEmpty);
    }
    expect(fake.requests, hasLength(6));
    expect(await repo.droppedConcepts(), {'k:c0'});
    final again = FakeProvider({});
    await filler(again, target: 1).fill();
    expect(again.requests, isEmpty);
  });

  test('I5: reels keep coming when the feed is already full', () async {
    await readyBook('k', 3);
    final seed = FakeProvider({'write_posts': [items([item('k:c0', 0)])]});
    await filler(seed, target: 1).fill();
    final fake = FakeProvider({'write_posts': [items([item('k:c1', 1, reel: true), item('k:c2', 2, reel: true)])]});
    await filler(fake, target: 1, reels: 2).fill();
    expect(fake.requests.single.user, contains('- k:c1 | c1 | s | units: 1 | reel: yes'));
    expect(await repo.countReady(const [PostKind.reel]), 2);
  });
}
