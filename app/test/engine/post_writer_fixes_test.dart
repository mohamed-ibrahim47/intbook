import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/concept_map.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/post_writer.dart';
import 'package:intbook/engine/provider.dart';
import 'package:intbook/import/extracted_book.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../support/fake_provider.dart';

import 'post_writer_test.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late ConceptMap map;
  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await repo.saveBook(book(), filePath: 'x');
    await repo.saveChapterConcepts('k', 0, const [
      RawConcept(name: 'Leader', summary: 'the node taking writes', prerequisites: [], units: [1, 2]),
      RawConcept(name: 'Follower', summary: 'copies the leader', prerequisites: [], units: [3]),
    ]);
    map = await repo.loadMap();
  });
  tearDown(() => repo.db.close());

  test('I3: posts that passed are kept when the retry hits the quota', () async {
    final fake = FakeProvider({
      'write_posts': [answer([item('k:leader', 1, 'a made-up quote that is nowhere'), item('k:follower', 3, followerQuote)])]
    }, quotaOnCall: 2);
    await expectLater(
        PostWriter(provider: fake, prompts: prompts, repo: repo)
            .write([WriteJob(concept: map.concepts['k:leader']!), WriteJob(concept: map.concepts['k:follower']!)]),
        throwsA(isA<QuotaExhausted>()));
    expect(await repo.conceptsWithPosts(), {'k:follower'});
  });

  test('I6: a unit just over the share with a long EPUB label is cut without crashing', () async {
    final label = '§ ${'Very long chapter title ' * 4}› Section';
    final b = ExtractedBook(
      bookId: 'e',
      title: 'E',
      format: 'epub',
      units: [TextUnit(bookId: 'e', index: 0, chapter: 0, label: label, text: 'z' * 59500)],
      chapters: const [Chapter(index: 0, title: 'C', firstUnit: 0, lastUnit: 0)],
    );
    await repo.saveBook(b, filePath: 'e');
    await repo.saveChapterConcepts('e', 0, const [RawConcept(name: 'Big', summary: 's', prerequisites: [], units: [0])]);
    final m = await repo.loadMap();
    final fake = FakeProvider({'write_posts': ['{"items":[]}', '{"items":[]}']});
    await PostWriter(provider: fake, prompts: prompts, repo: repo).write([WriteJob(concept: m.concepts['e:big']!)]);
    expect(fake.requests.first.user.length, lessThanOrEqualTo(60000));
  });
}
