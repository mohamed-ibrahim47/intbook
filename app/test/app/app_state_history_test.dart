import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'app_state_test.dart' show book, models, post, prompts;

Post historyPost(String concept) => Post(
    id: 'k:$concept#history',
    conceptId: 'k:$concept',
    bookId: 'k',
    kind: PostKind.history,
    language: 'en',
    source: SourceLabel.general,
    citations: const [],
    title: 'Where it came from',
    body: 'Long ago.',
    createdAt: DateTime.utc(2026, 12, 12, 9, 30));

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;

  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await repo.saveBook(book('k', 'Kafka Guide'), filePath: 'k');
    await repo.saveChapterConcepts('k', 0, const [RawConcept(name: 'Leader', summary: 's', prerequisites: [], units: [2])]);
    await repo.setBookStatus('k', 'ready');
    await repo.savePosts([post('k', 'leader', [2]), historyPost('leader')]);
  });
  tearDown(() => repo.db.close());

  AppState newState() => AppState(AppServices(repo: repo, prompts: prompts, models: models, keys: MemoryKeyStore()));

  test('history cards appear only with history mode on', () async {
    final s = newState();
    await s.refresh();
    expect(s.historyMode, isFalse);
    expect(s.feed.map((f) => f.post.kind), isNot(contains(PostKind.history)));
    await s.setHistoryMode(true);
    expect(s.historyMode, isTrue);
    expect(await repo.setting('history'), '1');
    expect(s.feed.map((f) => f.post.id), contains('k:leader#history'));
  });

  test('turning history mode off removes unseen history cards, even ones on screen', () async {
    await repo.setSetting('history', '1');
    final s = newState();
    await s.refresh();
    expect(s.historyMode, isTrue);
    expect(s.feed.map((f) => f.post.id), contains('k:leader#history'));
    await s.setHistoryMode(false);
    expect(s.feed.map((f) => f.post.id), isNot(contains('k:leader#history')));
    expect(await repo.setting('history'), '0');
  });
}
