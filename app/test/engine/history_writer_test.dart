import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/history_writer.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_provider.dart';
import 'feed_filler_test.dart' show book;

final prompts = Prompts.fromStrings({'write_history': 'H'}, {'write_history': {}});

String answer(List<Map<String, Object?>> items) => jsonEncode({'items': items});
Map<String, Object?> card(String id, {Map<String, String>? newer}) =>
    {'concept': id, 'title': 'Where $id came from', 'body': 'Long ago, $id.', 'newer': ?newer};

const sources = [WebSource(title: 'Paper', url: 'https://example.org/paper')];

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await repo.saveBook(book('k', 3), filePath: 'k');
    await repo.saveChapterConcepts('k', 0, const [
      RawConcept(name: 'c0', summary: 'the first idea', prerequisites: [], units: [0]),
      RawConcept(name: 'c1', summary: 'the second idea', prerequisites: [], units: [1, 2]),
    ]);
    await repo.setBookStatus('k', 'ready');
  });
  tearDown(() => repo.db.close());

  HistoryWriter writer(FakeProvider p) => HistoryWriter(provider: p, prompts: prompts, repo: repo, now: () => DateTime.utc(2026, 12, 12, 10));
  Future<List> concepts() async => [(await repo.loadMap()).concepts['k:c0']!, (await repo.loadMap()).concepts['k:c1']!];

  test('asks for a web-grounded answer with what the book says about each concept', () async {
    final fake = FakeProvider({'write_history': [answer([card('k:c0'), card('k:c1')])]}, webSources: sources);
    await writer(fake).write([...await concepts()]);
    final r = fake.requests.single;
    expect(r.task, 'write_history');
    expect(r.webSearch, isTrue);
    expect(r.user, contains('- k:c0 | c0 | the first idea | book: Book k'));
    expect(r.user, contains('WHAT THE BOOK SAYS'));
    expect(r.user, contains('fact number 1 is about the topic at hand'));
  });

  test('with sources: a web history card with links, saved ready', () async {
    final fake = FakeProvider({'write_history': [answer([card('k:c0', newer: {'text': 'Newer releases changed the default.', 'url': 'https://example.org/new'})])]},
        webSources: sources);
    final posts = await writer(fake).write([(await concepts()).first]);
    final p = posts.single;
    expect(p.kind, PostKind.history);
    expect(p.source, SourceLabel.web);
    expect(p.links.map((l) => l.url), ['https://example.org/paper']);
    expect(p.newer?.text, 'Newer releases changed the default.');
    expect(p.newer?.url, 'https://example.org/new');
    expect(p.citations, isEmpty);
    expect(await repo.countReady(const [PostKind.history]), 1);
  });

  test('without sources: general knowledge, and no "newer sources" claim', () async {
    final fake = FakeProvider({'write_history': [answer([card('k:c0', newer: {'text': 'x', 'url': 'https://e.org'})])]});
    final p = (await writer(fake).write([(await concepts()).first])).single;
    expect(p.source, SourceLabel.general);
    expect(p.links, isEmpty);
    expect(p.newer, isNull);
  });

  test('a newer note with a non-web link keeps its text and drops the link', () async {
    final fake = FakeProvider({'write_history': [answer([card('k:c0', newer: {'text': 'Changed.', 'url': 'javascript:alert(1)'})])]}, webSources: sources);
    final p = (await writer(fake).write([(await concepts()).first])).single;
    expect(p.newer?.text, 'Changed.');
    expect(p.newer?.url, isNull);
  });

  test('items for concepts that were not asked for are ignored', () async {
    final fake = FakeProvider({'write_history': [answer([card('k:c0'), card('k:other')])]});
    final posts = await writer(fake).write([(await concepts()).first]);
    expect(posts.map((p) => p.conceptId), ['k:c0']);
  });

  test('history posts round-trip through feed-pack JSON', () {
    final p = Post(
        id: 'k:c0#history#1',
        conceptId: 'k:c0',
        bookId: 'k',
        kind: PostKind.history,
        language: 'en',
        source: SourceLabel.web,
        citations: const [],
        title: 't',
        body: 'b',
        links: sources,
        newer: const NewerNote(text: 'n', url: 'https://e.org'),
        createdAt: DateTime.utc(2026));
    expect(Post.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map), p);
  });
}
