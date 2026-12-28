import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/book_figures.dart';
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

class _Cutter implements FigureCutter {
  final asked = <String>[];
  bool breaks = false;
  Future<void> Function()? during;
  CutFigure? answer = CutFigure(image: Uint8List.fromList([1, 2, 3]), width: 300, height: 200, caption: 'Figure 1-1. The leader and its followers');

  @override
  Future<CutFigure?> cut(String path, BookPicture picture) async {
    asked.add('${p.basename(path)} ${picture.unit} ${picture.number}');
    await during?.call();
    if (breaks) throw const FileSystemException('unreadable');
    return answer;
  }

  @override
  Future<void> close() async {}
}

const _quote = 'the leader sends every write to its followers';

Post _post(String id, {int unit = 1, String quote = _quote, Diagram? diagram, int minute = 0}) => Post(
    id: id, conceptId: 'k:leader', bookId: 'k', kind: PostKind.text, language: 'en', source: SourceLabel.book, diagram: diagram,
    title: 'One node takes the writes', body: 'It sends them on.', citations: [Citation(bookId: 'k', unit: unit, quote: quote)],
    createdAt: now.add(Duration(minutes: minute)));

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late Directory dir;
  late _Cutter cutter;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('figures');
    cutter = _Cutter();
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    TextUnit unit(int i, String text) => TextUnit(bookId: 'k', index: i, chapter: 0, label: 'p. ${i + 1}', text: text);
    final file = File(p.join(dir.path, 'k.pdf'))..writeAsBytesSync([0]);
    await repo.saveBook(
        ExtractedBook(bookId: 'k', title: 'Kafka Guide', format: 'pdf', units: [
          unit(0, 'Nothing here.'),
          unit(1, 'As Figure 1-1 shows, $_quote.\nFigure 1-1. The leader and its followers'),
          unit(2, 'A log is a file that only grows.'),
        ], chapters: const [
          Chapter(index: 0, title: 'One', firstUnit: 0, lastUnit: 2)
        ]),
        filePath: file.path);
    await repo.saveChapterConcepts('k', 0, const [RawConcept(name: 'Leader', summary: 's', prerequisites: [], units: [1])]);
    await repo.setBookStatus('k', 'ready');
    await repo.setSetting('matched:k', 'x');
  });
  tearDown(() async {
    await repo.db.close();
    dir.deleteSync(recursive: true);
  });

  final figures = 'figures';
  Future<AppState> start() async {
    final s = AppState(AppServices(
        repo: repo, prompts: Prompts.fromStrings({}, {}), models: models, keys: MemoryKeyStore(), now: () => now,
        booksDir: dir, figuresDir: Directory(p.join(dir.path, figures)), figureCutter: cutter))
      ..pictureStock = 0; // only the posts' own figures here
    await s.refresh();
    return s;
  }

  Future<void> settle(AppState s, String id) async {
    for (var i = 0; i < 200 && !s.figures.containsKey(id); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  test('an image never lands outside its folder, whatever the book is called', () {
    final figures = BookFigures(repo: repo, dir: Directory(p.join('x', 'figures')), cutter: _Cutter());
    const picture = BookPicture(unit: 4, type: PictureType.figure, number: '../5-3');
    for (final id in ['../../evil', r'..\evil', '/evil']) {
      expect(p.dirname(figures.pathOf(id, picture)), p.join('x', 'figures'));
    }
    expect(p.basename(figures.pathOf('3fa9c0d1e2b4a596', const BookPicture(unit: 4, type: PictureType.figure, number: '5-3'))), '3fa9c0d1e2b4a596-4-5_3.png');
  });

  test('a post gets the figure of its page, found once and kept', () async {
    await repo.savePosts([_post('a')]);
    var s = await start();
    await settle(s, 'a');
    final f = s.figureOf(s.feed.single.post)!;
    expect((f.caption, f.width, f.height, f.unit, f.page), ('Figure 1-1. The leader and its followers', 300, 200, 1, 'p. 2'));
    expect(File(f.path).readAsBytesSync(), [1, 2, 3]);
    expect(cutter.asked, ['k.pdf 1 1-1']);
    s.dispose();
    s = await start(); // the next start knows it before anything is drawn
    expect(s.figureOf(s.feed.single.post)?.path, f.path);
    expect(cutter.asked, hasLength(1));
  });

  test('a post on screen keeps its look; the figure joins after a pull', () async {
    await repo.savePosts([_post('a')]);
    final s = await start();
    expect(s.figureOf(s.feed.single.post), isNull); // drawn before it was found
    await settle(s, 'a');
    expect(s.figures['a'], isNotNull);
    expect(s.figureOf(s.feed.single.post), isNull);
    await s.pull();
    expect(s.figureOf(s.feed.single.post), isNotNull);
  });

  test('the same figure is not shown by two posts', () async {
    await repo.savePosts([_post('a'), _post('b', minute: 1)]);
    final s = await start();
    await settle(s, 'a');
    await settle(s, 'b');
    expect([s.figures['a'] == null, s.figures['b'] == null], unorderedEquals([true, false]));
    expect(cutter.asked, hasLength(1));
  });

  test('no figure on the page: the book is not opened, now or later', () async {
    await repo.savePosts([_post('a', unit: 2, quote: 'a file that only grows')]);
    var s = await start();
    await settle(s, 'a');
    s = await start();
    expect(s.figures, {'a': null});
    expect(cutter.asked, isEmpty);
  });

  test('a figure that cannot be cut cleanly leaves the post without one', () async {
    cutter.answer = null;
    await repo.savePosts([_post('a')]);
    var s = await start();
    await settle(s, 'a');
    expect(s.figures['a'], isNull);
    s = await start();
    expect(cutter.asked, hasLength(1));
  });

  test('an error costs only the picture, and the next start tries again', () async {
    cutter.breaks = true;
    await repo.savePosts([_post('a')]);
    var s = await start();
    await settle(s, 'a');
    expect((s.feed.length, s.figures['a']), (1, null));
    cutter.breaks = false;
    s = await start();
    await settle(s, 'a');
    expect(s.figures['a'], isNotNull);
  });

  test('a page that takes the whole app down is not tried again', () async {
    await repo.savePosts([_post('a')]);
    String? noted;
    cutter.during = () async => noted = await repo.setting('figure:a');
    final s = await start();
    await settle(s, 'a');
    expect(noted, '1'); // written before the page is touched
    expect(s.figures['a'], isNotNull);
  });

  test('a library from another phone has no images yet: they are cut again', () async {
    await repo.savePosts([_post('a')]);
    var s = await start();
    await settle(s, 'a');
    Directory(p.join(dir.path, figures)).deleteSync(recursive: true);
    s = await start();
    expect(s.figures, isEmpty);
    await settle(s, 'a');
    expect(File(s.figures['a']!.path).existsSync(), isTrue);
  });

  test("the book's file: where it was put, in the books folder after a move, or gone", () async {
    final s = await start();
    final kept = p.join(dir.path, 'k.pdf');
    expect(await s.bookFile('k'), kept);
    await repo.db.update('books', {'file_path': '/old/phone/books/k.pdf'});
    expect(await s.bookFile('k'), kept);
    File(kept).deleteSync();
    expect(await s.bookFile('k'), isNull);
    expect(await s.bookFile('nobody'), isNull);
    expect((await s.pageName('k', 1), await s.pageName('k', 99)), ('p. 2', ''));
  });
}
