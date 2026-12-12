import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'app_state_test.dart' show book, models, now, post, prompts;

Post reel(String b, String concept, List<int> units) => Post.fromJson({
      ...post(b, concept, units).toJson(),
      'id': '$b:$concept#reel',
      'kind': 'reel',
      'scenes': [
        {'caption': 'c', 'narration': 'n'}
      ],
    });

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;

  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    for (final (id, title) in [('k', 'Kafka Guide'), ('d', 'DDIA')]) {
      await repo.saveBook(book(id, title), filePath: id);
      await repo.saveChapterConcepts(id, 0, const [RawConcept(name: 'Leader', summary: 's', prerequisites: [], units: [2, 3])]);
      await repo.setBookStatus(id, 'ready');
    }
  });
  tearDown(() => repo.db.close());

  AppState state() => AppState(AppServices(repo: repo, prompts: prompts, models: models, keys: MemoryKeyStore(), now: () => now));

  test('reels hold only reel posts of unpaused books, with page labels', () async {
    await repo.savePosts([
      reel('k', 'leader', [2, 3]),
      post('k', 'leader', [2]),
      reel('d', 'leader', [2]),
    ]);
    await repo.setPaused('d', true);
    final s = state();
    await s.refresh();
    expect(s.reels.map((r) => (r.post.bookId, r.post.kind, r.pages)), [('k', PostKind.reel, 'p. 112–113')]);
    expect(s.feed.map((f) => f.post.kind), [PostKind.text]);
  });

  test('a reel marked seen stays in the list (no jump while watching)', () async {
    await repo.savePosts([reel('k', 'leader', [2])]);
    final s = state();
    await s.refresh();
    await s.markSeen(s.reels.single.post.id);
    expect(s.reels.single.seen, isTrue);
  });

  test('muting reels is remembered', () async {
    final s = state();
    await s.refresh();
    expect(s.reelsMuted, isFalse);
    await s.setReelsMuted(true);
    final again = state();
    await again.refresh();
    expect(again.reelsMuted, isTrue);
  });
}
