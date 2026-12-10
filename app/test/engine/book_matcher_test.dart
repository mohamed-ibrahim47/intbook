import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/book_matcher.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:intbook/engine/provider.dart';
import 'package:intbook/import/extracted_book.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_provider.dart';

ExtractedBook book(String id) => ExtractedBook(
      bookId: id,
      title: id,
      format: 'pdf',
      units: [for (var i = 0; i < 2; i++) TextUnit(bookId: id, index: i, chapter: 0, label: 'p. $i', text: 't')],
      chapters: const [Chapter(index: 0, title: 'C', firstUnit: 0, lastUnit: 1)],
    );

RawConcept raw(String name) => RawConcept(name: name, summary: '$name s', prerequisites: const [], units: const [0]);
final prompts = Prompts.fromStrings({'match_books': 'SYS'}, {'match_books': {}});

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    for (final id in ['k', 'd', 'x']) {
      await repo.saveBook(book(id), filePath: id);
    }
    await repo.saveChapterConcepts('k', 0, [raw('Replica'), raw('ISR')]);
    await repo.saveChapterConcepts('d', 0, [raw('Replication'), raw('B-Tree')]);
  });
  tearDown(() => repo.db.close());

  test('links valid pairs both ways, ignores unknown, same-book and self pairs', () async {
    final fake = FakeProvider({
      'match_books': [
        '{"links":[{"a":"k:replica","b":"d:replication"},{"a":"k:replica","b":"d:ghost"},'
            '{"a":"k:replica","b":"k:isr"},{"a":"k:isr","b":"k:isr"},{"a":"d:b tree","b":"d:replication"}]}'
      ]
    });
    final n = await BookMatcher(provider: fake, prompts: prompts, repo: repo).match('k');
    expect(n, 1);
    final map = await repo.loadMap();
    expect(map.linkedTo('k:replica'), {'d:replication'});
    expect(map.linkedTo('d:replication'), {'k:replica'});
    expect(map.linkedTo('k:isr'), isEmpty);
    expect(map.linkedTo('d:b tree'), isEmpty); // neither side is the new book
    final r = fake.requests.single;
    expect((r.task, r.tier, r.system), ('match_books', ModelTier.cheap, 'SYS'));
    expect(r.user, contains('NEW BOOK'));
    expect(r.user, contains('- k:replica | Replica | Replica s'));
    expect(r.user, contains('- d:replication | Replication | Replication s'));
    expect(await repo.setting('matched:k'), isNotNull);
  });

  test('no request when no other book has concepts', () async {
    final fake = FakeProvider({});
    final n = await BookMatcher(provider: fake, prompts: prompts, repo: repo).match('x');
    expect(n, 0);
    expect(fake.requests, isEmpty);
    expect(await repo.setting('matched:x'), isNotNull);
  });

  test('invalid JSON is retried once, then ProviderError', () async {
    final fake = FakeProvider({'match_books': ['nope', '{"links": 3}']});
    await expectLater(BookMatcher(provider: fake, prompts: prompts, repo: repo).match('k'), throwsA(isA<ProviderError>()));
    expect(fake.requests, hasLength(2));
    expect(await repo.setting('matched:k'), isNull);
  });
}
