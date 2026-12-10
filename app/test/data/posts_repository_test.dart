import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/import/extracted_book.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

ExtractedBook book(String id) => ExtractedBook(
      bookId: id,
      title: id,
      format: 'pdf',
      units: [for (var i = 0; i < 4; i++) TextUnit(bookId: id, index: i, chapter: 0, label: 'p. $i', text: 't')],
      chapters: const [Chapter(index: 0, title: 'C', firstUnit: 0, lastUnit: 3)],
    );

Post p(String concept, PostKind kind, int n) => Post(
      id: '$concept#${kind.name}#$n',
      conceptId: concept,
      bookId: concept.split(':').first,
      kind: kind,
      language: 'en',
      source: SourceLabel.book,
      citations: const [],
      title: 't',
      body: 'b',
      slides: kind == PostKind.carousel ? const [Slide(caption: 'a'), Slide(caption: 'b')] : const [],
      scenes: kind == PostKind.reel ? const [ReelScene(caption: 'c', narration: 'n')] : const [],
      quiz: kind == PostKind.quiz ? const Quiz(question: 'q', options: ['a', 'b'], answer: 1, explanation: '') : null,
      createdAt: DateTime.utc(2026, 12, 11, 0, 0, n),
    );

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await repo.saveBook(book('k'), filePath: 'x');
    await repo.saveBook(book('d'), filePath: 'y');
    await repo.saveChapterConcepts('k', 0, const [RawConcept(name: 'Leader', summary: 's', prerequisites: [], units: [1])]);
    await repo.saveChapterConcepts('d', 0, const [RawConcept(name: 'Leaders', summary: 's', prerequisites: [], units: [2])]);
  });
  tearDown(() => repo.db.close());

  test('posts are saved, read back oldest first, and counted by kind; quizzes are held', () async {
    await repo.savePosts([p('k:leader', PostKind.text, 2), p('k:leader', PostKind.reel, 1), p('k:leader', PostKind.quiz, 3)]);
    await repo.savePosts([p('d:leader', PostKind.carousel, 4)]);
    expect(await repo.countReady(const [PostKind.text, PostKind.carousel]), 2);
    expect(await repo.countReady(const [PostKind.reel]), 1);
    expect(await repo.countReady(const [PostKind.quiz]), 0);
    final feed = await repo.readyPosts(kinds: const [PostKind.text, PostKind.carousel], limit: 10);
    expect(feed.map((x) => x.id), ['k:leader#text#2', 'd:leader#carousel#4']);
    expect(feed.first, p('k:leader', PostKind.text, 2));
    expect(await repo.conceptsWithPosts(), {'k:leader', 'd:leader'});
  });

  test('marking a post seen marks its concept seen and removes it from ready', () async {
    await repo.savePosts([p('k:leader', PostKind.text, 1)]);
    await repo.markPostSeen('k:leader#text#1');
    expect(await repo.seenConcepts(), {'k:leader'});
    expect(await repo.countReady(const [PostKind.text]), 0);
  });

  test('cross-book links load both ways into the map', () async {
    await repo.linkConcepts('k:leader', 'd:leader');
    final map = await repo.loadMap();
    expect(map.linkedTo('k:leader'), {'d:leader'});
    expect(map.linkedTo('d:leader'), {'k:leader'});
    expect(map.linkedTo('k:nothing'), isEmpty);
  });
}
