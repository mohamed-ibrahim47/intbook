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

ExtractedBook book(List<String> titles) => ExtractedBook(
      bookId: 'k',
      title: 'K',
      format: 'pdf',
      units: [
        for (var i = 0; i < titles.length * 2; i++)
          TextUnit(bookId: 'k', index: i, chapter: i ~/ 2, label: 'p. ${i + 1}', text: 'text $i')
      ],
      chapters: [
        for (var c = 0; c < titles.length; c++) Chapter(index: c, title: titles[c], firstUnit: c * 2, lastUnit: c * 2 + 1)
      ],
    );

const good = '{"concepts":[{"name":"Topic","summary":"s","prerequisites":[],"units":[2]}]}';
final prompts = Prompts.fromStrings({'map_chapter': 'S'}, {'map_chapter': {}});

class _Flaky implements AiProvider {
  int calls = 0;
  @override
  String get id => 'flaky';
  @override
  Future<AiResponse> complete(AiRequest r) async {
    calls++;
    throw ProviderError('network error', transient: true);
  }

  @override
  Future<bool> validateKey() async => true;
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  setUp(() async => repo = Repository(await openIntbookDb(inMemoryDatabasePath)));
  tearDown(() => repo.db.close());

  test('front matter, index and about-the-author chapters are skipped without a request', () async {
    await repo.saveBook(book(['Front matter', '1. Topics', 'Index', 'About the Authors']), filePath: 'x');
    final fake = FakeProvider({'map_chapter': [good]});
    final p = await MapBuilder(provider: fake, prompts: prompts, repo: repo).buildAll('k');
    expect(fake.requests, hasLength(1));
    expect(fake.requests.single.user, contains('<<unit 2 |'));
    expect(p.done, isTrue);
    expect(await repo.bookStatus('k'), 'ready');
    expect(await repo.skippedChapters('k'), [0, 2, 3]);
  });

  test('a chapter whose answer fails on 3 runs is skipped and mapping moves on', () async {
    await repo.saveBook(book(['1. Bad', '2. Good']), filePath: 'x');
    final fake = FakeProvider({'map_chapter': ['x', 'x', 'x', 'x', 'x', 'x', '{"concepts":[]}']});
    final b = MapBuilder(provider: fake, prompts: prompts, repo: repo);
    await expectLater(b.buildAll('k'), throwsA(isA<ProviderError>()));
    await expectLater(b.buildAll('k'), throwsA(isA<ProviderError>()));
    final p = await b.buildAll('k');
    expect(p.done, isTrue);
    expect(await repo.skippedChapters('k'), [0]);
    expect(fake.requests, hasLength(7));
  });

  test('transient errors (network, overload) never cause a skip', () async {
    await repo.saveBook(book(['1. One']), filePath: 'x');
    final flaky = _Flaky();
    final b = MapBuilder(provider: flaky, prompts: prompts, repo: repo);
    for (var i = 0; i < 5; i++) {
      await expectLater(b.buildAll('k'), throwsA(isA<ProviderError>()));
    }
    expect(await repo.skippedChapters('k'), isEmpty);
    expect(await repo.firstUnmappedChapter('k'), 0);
  });
}
