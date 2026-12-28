import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/book_pictures.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:intbook/import/extracted_book.dart';
import 'package:intbook/import/figure_cutter.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'app_state_test.dart' show models, now;

/// Cuts what the test says is there; the caption is the page's own.
class _Cutter implements FigureCutter {
  _Cutter(this.captions);
  final Map<String, String> captions;
  final asked = <String>[], broken = <String>{}, unclean = <String>{};
  int height = 200;

  @override
  Future<CutFigure?> cut(String path, BookPicture picture) async {
    final name = '${picture.type.name} ${picture.number}';
    asked.add(name);
    if (broken.contains(name)) throw const FileSystemException('unreadable');
    if (unclean.contains(name)) return null;
    return CutFigure(image: Uint8List.fromList([1]), width: 300, height: height, caption: captions[name]!);
  }

  @override
  Future<void> close() async {}
}

const _captions = {
  'figure 1-1': 'Figure 1-1. One write, copied to two followers',
  'figure 1-2': 'Figure 1-2. A leader that is being replaced',
  'figure 1-3': 'Figure 1-3. How a log is cut into segments',
  'table 1-1': 'Table 1-1. What each setting can lose',
  'figure 2-1': 'Figure 2-1. A group of readers shares the work',
};

String _about(String name) => '$name shows what happens to a write on its way to the disk. '
    'The leader keeps every entry in its own log before anybody else sees it. Each follower then asks for what comes after its last entry.';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late Directory dir;
  late _Cutter cutter;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('pictures');
    cutter = _Cutter(_captions);
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    TextUnit unit(int i, int chapter, String text) => TextUnit(bookId: 'k', index: i, chapter: chapter, label: 'p. ${i + 1}', text: text);
    final file = File(p.join(dir.path, 'k.pdf'))..writeAsBytesSync([0]);
    await repo.saveBook(
        ExtractedBook(bookId: 'k', title: 'Kafka Guide', format: 'pdf', units: [
          unit(0, 0, '${_about('Figure 1-1')}\n${_captions['figure 1-1']}'),
          unit(1, 0, '${_about('Figure 1-2')}\n${_captions['figure 1-2']}\n${_about('Table 1-1')}\n${_captions['table 1-1']}'),
          unit(2, 0, '${_about('Figure 1-3')}\n${_captions['figure 1-3']}'),
          unit(3, 1, '${_about('Figure 2-1')}\n${_captions['figure 2-1']}'),
        ], chapters: const [
          Chapter(index: 0, title: 'One', firstUnit: 0, lastUnit: 2),
          Chapter(index: 1, title: 'Two', firstUnit: 3, lastUnit: 3),
        ]),
        filePath: file.path);
    await repo.saveChapterConcepts('k', 0, const [
      RawConcept(name: 'Leader', summary: 's', prerequisites: [], units: [0, 1]),
      RawConcept(name: 'Segment', summary: 's', prerequisites: [], units: [2]),
    ]);
    await repo.saveChapterConcepts('k', 1, const [RawConcept(name: 'Group', summary: 's', prerequisites: [], units: [3])]);
    await repo.setBookStatus('k', 'ready');
    await repo.setSetting('matched:k', 'x');
  });
  tearDown(() async {
    await repo.db.close();
    dir.deleteSync(recursive: true);
  });

  Post lesson(String idea, {int minute = 0}) => Post(
      id: 'lesson $idea', conceptId: 'k:$idea', bookId: 'k', kind: PostKind.carousel, language: 'en', source: SourceLabel.book, title: 'About $idea', body: '',
      slides: const [Slide(caption: 'a'), Slide(caption: 'b')], citations: const [], createdAt: now.add(Duration(minutes: minute)));

  AppState? open;
  Future<AppState> start() async {
    open?.dispose();
    final s = open = AppState(AppServices(
        repo: repo, prompts: Prompts.fromStrings({}, {}), models: models, keys: MemoryKeyStore(), now: () => now,
        booksDir: dir, figuresDir: Directory(p.join(dir.path, 'figures')), figureCutter: cutter));
    await s.refresh();
    return s;
  }

  /// Waits until nothing has been added for a while.
  Future<List<FeedItem>> all(AppState s) async {
    var last = -1;
    for (var i = 0; i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
      final n = s.pictures.length + s.reels.length;
      if (n == last && !s.findingPictures) break;
      last = n;
    }
    return [...s.pictures, ...s.reels];
  }

  List<String> names(Iterable<FeedItem> items) => [for (final f in items) '${f.post.picture!.type.name} ${f.post.picture!.number}'];

  test('the pictures of taught ideas become posts with the book’s own words; the others wait for their lesson', () async {
    await repo.savePosts([lesson('leader')]);
    final s = await start();
    final made = await all(s);
    expect(names(made), unorderedEquals(['figure 1-1', 'figure 1-2', 'table 1-1']));
    final f = made.firstWhere((f) => f.post.picture!.number == '1-1' && f.post.picture!.type == PictureType.figure);
    expect((f.post.title, f.conceptName, f.pages), ('One write, copied to two followers', 'Leader', 'p. 1'));
    expect(f.post.body, startsWith('Figure 1-1 shows what happens'));
    expect(File(s.figureOf(f.post)!.path).existsSync(), isTrue);
    expect(names(made), isNot(contains('figure 2-1')));
    await repo.savePosts([lesson('group', minute: 1)]);
    await s.refresh();
    expect(names(await all(s)), contains('figure 2-1'));
  });

  test('ideas take turns, the unread ones first, and nothing is made twice', () async {
    await repo.savePosts([lesson('leader'), lesson('segment', minute: 1), lesson('group', minute: 2)]);
    await repo.markPostSeen('lesson leader', at: now);
    var s = await start();
    await all(s);
    expect(cutter.asked, ['figure 1-3', 'figure 2-1', 'figure 1-1', 'figure 1-2', 'table 1-1']);
    s = await start();
    expect(await all(s), hasLength(5));
    expect(cutter.asked, hasLength(5));
  });

  test('they are a mix of posts, guesses and reels, and never count as something the AI wrote', () async {
    await repo.savePosts([lesson('leader'), lesson('segment', minute: 1), lesson('group', minute: 2)]);
    final s = await start();
    final made = await all(s);
    expect(made.where((f) => f.post.quiz != null), hasLength(1));
    expect(s.reels.map((r) => r.post.scenes.length), [3]);
    expect(s.pictures.every((f) => f.post.scenes.isEmpty), isTrue);
    expect(s.feed.every((f) => f.post.kind != PostKind.figure), isTrue);
    expect(await repo.countReady(const [PostKind.reel]), 0);
    expect(await repo.postTitles('k:leader'), ['About leader']);
  });

  test('one that cannot be cut out is left out for good; a broken read is tried at the next start', () async {
    cutter.unclean.add('figure 1-1');
    cutter.broken.add('figure 1-2');
    await repo.savePosts([lesson('leader')]);
    var s = await start();
    expect(names(await all(s)), ['table 1-1']);
    cutter.broken.clear();
    cutter.asked.clear();
    s = await start();
    expect(names(await all(s)), unorderedEquals(['table 1-1', 'figure 1-2']));
    expect(cutter.asked, ['figure 1-2']);
  });

  test('a table that would be too small to read is left out', () async {
    cutter.height = 500;
    await repo.savePosts([lesson('leader')]);
    expect(names(await all(await start())), unorderedEquals(['figure 1-1', 'figure 1-2']));
  });

  test('a picture a lesson already shows does not come again', () async {
    await repo.savePosts([
      Post(id: 'a', conceptId: 'k:leader', bookId: 'k', kind: PostKind.text, language: 'en', source: SourceLabel.book, title: 'One node takes the writes', body: 'x',
          citations: const [Citation(bookId: 'k', unit: 0, quote: 'Figure 1-1 shows what happens to a write')], createdAt: now)
    ]);
    final s = await start();
    expect(names(await all(s)), unorderedEquals(['figure 1-2', 'table 1-1']));
    expect(s.figures['a']!.caption, _captions['figure 1-1']);
  });

  test('seeing one doesn’t mark its idea as learned, and a pull takes it away', () async {
    await repo.savePosts([lesson('segment')]);
    final s = await start();
    final f = (await all(s)).single;
    await s.markSeen(f.post.id);
    expect(await repo.seenConcepts(), isEmpty);
    expect(s.pictures.single.seen, isTrue);
    await s.pull();
    expect(s.pictures, isEmpty);
  });

  test('a guess keeps its answer; a hidden picture stays away', () async {
    await repo.savePosts([lesson('leader'), lesson('segment', minute: 1), lesson('group', minute: 2)]);
    var s = await start();
    await all(s);
    final guess = s.pictures.firstWhere((f) => f.post.quiz != null).post;
    await s.answerGuess(guess.id, 2);
    await s.answerGuess(guess.id, 0); // the first one counts
    expect(s.pictures.firstWhere((f) => f.post.id == guess.id).answered, 2);
    s = await start();
    expect((await s.thread(guess.conceptId)).firstWhere((f) => f.post.id == guess.id).answered, 2);
    final other = s.pictures.firstWhere((f) => f.post.id != guess.id).post;
    await s.hidePicture(other.id);
    expect(s.pictures.any((f) => f.post.id == other.id), isFalse);
    s = await start();
    expect((await all(s)).any((f) => f.post.id == other.id), isFalse);
  });

  test('a library from another phone: the images are cut again before the posts show', () async {
    await repo.savePosts([lesson('segment')]);
    await all(await start());
    Directory(p.join(dir.path, 'figures')).deleteSync(recursive: true);
    final s = await start();
    expect(s.pictures, isEmpty);
    final f = (await all(s)).single;
    expect(File(s.figureOf(f.post)!.path).existsSync(), isTrue);
  });

  test('only a small stock is kept ready', () async {
    await repo.savePosts([lesson('leader'), lesson('segment', minute: 1), lesson('group', minute: 2)]);
    final s = await start();
    s.pictureStock = 2;
    await s.refresh();
    expect((await all(s)).length, lessThan(5));
  });
}
