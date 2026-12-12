import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'app_state_test.dart' show book, models, post, prompts;

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('export then import into another phone: the feed shows the library', () async {
    final root = await Directory.systemTemp.createTemp('intbook-state-archive-');
    addTearDown(() => root.delete(recursive: true));
    Future<AppState> phone(String name) async {
      final dir = Directory(p.join(root.path, name))..createSync();
      final repo = Repository(await openIntbookDb(p.join(root.path, '$name.db')));
      addTearDown(repo.db.close);
      return AppState(AppServices(repo: repo, prompts: prompts, models: models, keys: MemoryKeyStore(), booksDir: dir));
    }

    final a = await phone('a');
    await a.services.repo.saveBook(book('k', 'Kafka Guide'), filePath: 'k');
    await a.services.repo.saveChapterConcepts('k', 0, const [RawConcept(name: 'Leader', summary: 's', prerequisites: [], units: [2])]);
    await a.services.repo.setBookStatus('k', 'ready');
    await a.services.repo.savePosts([post('k', 'leader', [2])]);
    final bytes = await a.exportBytes();

    final b = await phone('b');
    await b.refresh();
    expect(b.feed, isEmpty);
    expect(await b.importBytes(bytes), 'Library imported.');
    expect(b.feed.map((f) => f.post.id), ['k:leader#text']);
    expect(await b.importBytes([1, 2, 3]), 'This file is not an IntBook library.');
    expect(b.feed, hasLength(1));
  });
}
