import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/concept_map.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/history_writer.dart';
import 'package:intbook/engine/post_writer.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_provider.dart';
import 'post_writer_test.dart' show answer, book, item, leaderQuote;

final prompts = Prompts.fromStrings({'write_posts': 'SYS', 'write_history': 'H'}, {'write_posts': {}, 'write_history': {}});

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late ConceptMap map;

  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await repo.saveBook(book(), filePath: 'x');
    await repo.saveChapterConcepts('k', 0, const [RawConcept(name: 'Leader', summary: 's', prerequisites: [], units: [1, 2])]);
    map = await repo.loadMap();
  });
  tearDown(() => repo.db.close());

  Future<(FakeProvider, List)> writePosts() async {
    final fake = FakeProvider({'write_posts': [answer([item('k:leader', 1, leaderQuote)])]});
    final r = await PostWriter(provider: fake, prompts: prompts, repo: repo).write([WriteJob(concept: map.concepts['k:leader']!)]);
    return (fake, r.posts);
  }

  test('posts are English by default and say so in the request', () async {
    final (fake, posts) = await writePosts();
    expect(fake.requests.single.user, startsWith('LANGUAGE: English\n'));
    expect(posts.map((p) => p.language).toSet(), {'en'});
  });

  test('with Arabic chosen, the request asks for Arabic and posts are marked ar', () async {
    await repo.setSetting('language', 'ar');
    final (fake, posts) = await writePosts();
    expect(fake.requests.single.user, startsWith('LANGUAGE: Arabic'));
    expect(fake.requests.single.user, contains('keep code, identifiers and technical terms in English'));
    expect(posts.map((p) => p.language).toSet(), {'ar'});
  });

  test('changing the language leaves earlier posts as they were', () async {
    final (_, before) = await writePosts();
    await repo.setSetting('language', 'ar');
    final stored = await repo.readyPosts(kinds: [before.first.kind]);
    expect(stored.single.language, 'en');
  });

  test('history cards follow the language too', () async {
    await repo.setSetting('language', 'ar');
    final fake = FakeProvider({
      'write_history': [jsonEncode({'items': [{'concept': 'k:leader', 'title': 't', 'body': 'b'}]})]
    });
    final posts = await HistoryWriter(provider: fake, prompts: prompts, repo: repo).write([map.concepts['k:leader']!]);
    expect(fake.requests.single.user, startsWith('LANGUAGE: Arabic'));
    expect(posts.single.language, 'ar');
  });
}
