import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/map_builder.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:intbook/engine/provider.dart';
import 'package:intbook/import/extracted_book.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_provider.dart';

/// 3 chapters of 4 units each, labels p. 1 .. p. 12.
ExtractedBook book({int unitChars = 20}) => ExtractedBook(
      bookId: 'k',
      title: 'Kafka',
      format: 'pdf',
      units: [
        for (var i = 0; i < 12; i++)
          TextUnit(bookId: 'k', index: i, chapter: i ~/ 4, label: 'p. ${i + 1}', text: 'u$i '.padRight(unitChars, 'x'))
      ],
      chapters: const [
        Chapter(index: 0, title: 'One', firstUnit: 0, lastUnit: 3),
        Chapter(index: 1, title: 'Two', firstUnit: 4, lastUnit: 7),
        Chapter(index: 2, title: 'Three', firstUnit: 8, lastUnit: 11),
      ],
    );

String answer(List<(String name, List<int> units, List<String> prereqs)> cs) => jsonEncode({
      'concepts': [
        for (final (n, u, p) in cs) {'name': n, 'summary': '$n summary', 'prerequisites': p, 'units': u}
      ]
    });

final prompts = Prompts.fromStrings({'map_chapter': 'SYSTEM'}, {
  'map_chapter': {'type': 'object'}
});

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;

  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
  });
  tearDown(() => repo.db.close());

  MapBuilder builder(FakeProvider p) => MapBuilder(provider: p, prompts: prompts, repo: repo);

  test('maps chapters in order and marks the book ready', () async {
    await repo.saveBook(book(), filePath: 'x');
    final fake = FakeProvider({
      'map_chapter': [
        answer([('Topic', [0, 1], [])]),
        answer([('Partition', [5], ['Topic'])]),
        answer([('Replica', [9], ['Partition'])]),
      ]
    });
    final progress = await builder(fake).buildAll('k');
    expect(fake.requests, hasLength(3));
    expect(fake.requests.every((r) => r.task == 'map_chapter' && r.tier == ModelTier.cheap), isTrue);
    expect(fake.requests.first.system, 'SYSTEM');
    expect(progress.done, isTrue);
    expect((progress.mappedChapters, progress.totalChapters), (3, 3));
    expect(await repo.bookStatus('k'), 'ready');
    final map = await repo.loadMap();
    expect(map.concepts.keys.toSet(), {'k:topic', 'k:partition', 'k:replica'});
    expect(map.prereqsOf('k:replica'), {'k:partition'});
  });

  test('user message carries unit markers', () async {
    await repo.saveBook(book(), filePath: 'x');
    final fake = FakeProvider({
      'map_chapter': [answer([('Topic', [0], [])])]
    });
    await builder(fake).buildNext('k');
    expect(fake.requests.single.user, contains('<<unit 0 | p. 1>>\n'));
    expect(fake.requests.single.user, contains('<<unit 3 | p. 4>>\n'));
    expect(fake.requests.single.user, isNot(contains('<<unit 4 |')));
  });

  test('a chapter over 60,000 characters is split into parts', () async {
    final big = ExtractedBook(
      bookId: 'k',
      title: 'Big',
      format: 'pdf',
      units: [for (var i = 0; i < 15; i++) TextUnit(bookId: 'k', index: i, chapter: 0, label: 'p. $i', text: 'y' * 10000)],
      chapters: const [Chapter(index: 0, title: 'Huge', firstUnit: 0, lastUnit: 14)],
    );
    await repo.saveBook(big, filePath: 'x');
    final fake = FakeProvider({
      'map_chapter': [
        answer([('Alpha', [0], [])]),
        answer([('Beta', [7], [])]),
        answer([('Alpha', [13], [])]),
      ]
    });
    final progress = await builder(fake).buildNext('k');
    expect(fake.requests, hasLength(3));
    for (final r in fake.requests) {
      expect(r.user.length, lessThanOrEqualTo(60000 + 15 * 40));
    }
    expect(progress.done, isTrue);
    final map = await repo.loadMap();
    expect(map.concepts['k:alpha']!.units, [0, 13]);
    expect(map.concepts.keys.toSet(), {'k:alpha', 'k:beta'});
  });

  test('units outside the chapter are dropped', () async {
    await repo.saveBook(book(), filePath: 'x');
    final fake = FakeProvider({
      'map_chapter': [
        answer([
          ('Topic', [1, 999], []),
          ('Elsewhere', [7], []),
        ])
      ]
    });
    await builder(fake).buildNext('k');
    final map = await repo.loadMap();
    expect(map.concepts.keys, ['k:topic']);
    expect(map.concepts['k:topic']!.units, [1]);
  });

  test('invalid JSON is retried once, then the chapter fails with ProviderError', () async {
    await repo.saveBook(book(), filePath: 'x');
    final fake = FakeProvider({
      'map_chapter': ['not json', '{"concepts": "wrong shape"}']
    });
    await expectLater(builder(fake).buildNext('k'), throwsA(isA<ProviderError>()));
    expect(fake.requests, hasLength(2));
    expect(await repo.bookStatus('k'), 'mapping');
    expect(await repo.firstUnmappedChapter('k'), 0);
  });

  test('invalid JSON once then a good answer maps the chapter', () async {
    await repo.saveBook(book(), filePath: 'x');
    final fake = FakeProvider({
      'map_chapter': ['{oops', answer([('Topic', [0], [])])]
    });
    final progress = await builder(fake).buildNext('k');
    expect(progress.mappedChapters, 1);
  });

  test('quota exhausted pauses and resumes', () async {
    await repo.saveBook(book(), filePath: 'x');
    final t = DateTime.utc(2026, 12, 11, 8);
    final first = FakeProvider({
      'map_chapter': [answer([('Topic', [0], [])])]
    }, quotaOnCall: 2, quotaResetsAt: t);
    final paused = await builder(first).buildAll('k');
    expect(paused.waitingUntil, t);
    expect(paused.mappedChapters, 1);
    expect(paused.done, isFalse);

    final second = FakeProvider({
      'map_chapter': [
        answer([('Partition', [4], [])]),
        answer([('Replica', [8], [])]),
      ]
    });
    final resumed = await builder(second).buildAll('k');
    expect(second.requests.first.user, contains('<<unit 4 | p. 5>>'));
    expect(resumed.done, isTrue);
    expect(resumed.waitingUntil, isNull);
  });
}
