import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/book_figures.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/book_pictures.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/book_page_screen.dart';
import 'package:intbook/ui/feed_screen.dart';
import 'package:intbook/ui/picture_card.dart';
import 'package:intbook/ui/reel_card.dart';
import 'package:intbook/ui/reels_screen.dart';
import 'package:intbook/ui/share_post.dart';
import 'package:intbook/ui/theme.dart';
import 'package:intbook/ui/thread_screen.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../support/drawn_pictures.dart';
import '../support/fake_app_state.dart';
import '../support/fake_narrator.dart';
import 'feed_screen_test.dart' show row, t0;
import 'social_feed_test.dart' show fpost;

const _said = ['The producer sends the entry to the leader, which writes it to its own log.', 'Each follower then asks for everything after the last entry it has.'];

FeedItem _picture(String id,
        {PictureType type = PictureType.figure, String title = 'One write, copied to two followers', String number = '5-1', bool guess = false, bool reel = false, List<String> said = _said, String concept = 'k:leader', String name = 'Leader replica'}) =>
    FeedItem(
      post: Post(
          id: id,
          conceptId: concept,
          bookId: 'k',
          kind: PostKind.figure,
          language: 'en',
          source: SourceLabel.book,
          citations: [if (said.isNotEmpty) Citation(bookId: 'k', unit: 3, quote: said.join(' '))],
          title: title,
          body: said.join(' '),
          quiz: guess
              ? Quiz(question: 'What does this picture show?', options: ['A leader that is being replaced', title, 'A reader that joins a group'], answer: 1, explanation: '')
              : null,
          scenes: reel ? [for (final s in said) ReelScene(caption: s, narration: s)] : const [],
          picture: BookPicture(unit: 4, type: type, number: number),
          createdAt: t0),
      bookTitle: 'Kafka: The Definitive Guide',
      conceptName: name,
      pages: 'p. 113',
    );

void main() {
  late AppServices services;
  late Directory dir;
  late File figure, table;
  setUp(() async {
    services = await testServices(now: () => t0);
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    dir = Directory.systemTemp.createTempSync('picture');
    figure = File('${dir.path}/f.png')..writeAsBytesSync(await drawnFigure());
    table = File('${dir.path}/t.png')..writeAsBytesSync(await drawnTable());
  });
  tearDown(() async {
    pdfView = defaultPdfView;
    shareText = defaultShareText;
    await services.repo.db.close();
    dir.deleteSync(recursive: true);
  });

  Future<void> show(WidgetTester t, FakeAppState s, [Widget home = const FeedScreen()]) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    for (final f in [...s.pictures, ...s.reels, for (final l in s.threads.values) ...l]) {
      final p = f.post.picture;
      if (p == null) continue;
      final tab = p.type == PictureType.table;
      s.figures[f.post.id] = PostFigure(path: (tab ? table : figure).path, width: 1000, height: tab ? 330 : 420, caption: '${f.post.title}, drawn', unit: 4, page: 'p. 113');
    }
    // Loaded before the card asks for it: a load that starts on the test's clock never ends.
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() async {
      for (final f in [figure, table]) {
        await precacheImage(FileImage(f), t.element(find.byType(SizedBox)));
      }
    });
    await t.pumpWidget(AppScope(state: s, child: MaterialApp(debugShowCheckedModeBanner: false, theme: intbookTheme(Brightness.dark), home: home)));
    await t.pump();
  }

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(milliseconds: 400));
  }

  List<int> watchPdf() {
    final asked = <int>[];
    pdfView = (path, unit, quotes, onPage) {
      asked.add(unit);
      return const Text('the page');
    };
    return asked;
  }

  testWidgets('a picture of the book is a post of its own, after the lesson on its idea', (t) async {
    final s = FakeAppState(services,
        feed: [fpost('a', body: 'Every partition has one leader. Producers send every write to it.')],
        pictures: [_picture('x')],
        books: [row('ready')])
      ..files['k'] = 'k.pdf';
    await show(t, s);
    expect(find.text('Figure'), findsOneWidget);
    expect(find.textContaining('“The producer sends', findRichText: true), findsOneWidget);
    await expectLater(find.byType(FeedScreen), matchesGoldenFile('goldens/feed_picture.png'));
    final asked = watchPdf();
    await t.tap(find.byType(PictureFrame));
    await t.pump(const Duration(milliseconds: 400)); // a double tap would be "Got it"
    await t.pumpAndSettle();
    expect(asked, contains(4)); // the picture's own page, not the one that speaks of it
    await end(t);
  });

  testWidgets('a table with no words about it, and a guess', (t) async {
    final s = FakeAppState(services,
        pictures: [_picture('x', type: PictureType.table, title: 'What each setting can lose', number: '5-2', said: const []), _picture('g', guess: true)], books: [row('ready')])
      ..files['k'] = 'k.pdf';
    await show(t, s);
    expect(find.text('Table'), findsOneWidget);
    await expectLater(find.byType(FeedScreen), matchesGoldenFile('goldens/feed_picture_table.png'));
    await end(t);
  });

  testWidgets('a guess tells nothing before the answer, then where the picture is and what the book says', (t) async {
    final s = FakeAppState(services, pictures: [_picture('g', guess: true)], books: [row('ready')])..files['k'] = 'k.pdf';
    await show(t, s);
    final asked = watchPdf();
    expect(find.textContaining('producer sends', findRichText: true), findsNothing);
    expect(find.bySemanticsLabel(RegExp('drawn')), findsNothing); // the caption is not read out either
    await t.tap(find.byType(PictureFrame), warnIfMissed: false);
    await t.tap(find.text('Kafka: The Definitive Guide'), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(asked, isEmpty);
    final texts = <String>[];
    shareText = (x) async => texts.add(x);
    await t.tap(find.byTooltip('Share'));
    expect(texts.single, isNot(contains('One write')));

    await t.tap(find.text('A reader that joins a group'));
    await t.pump();
    expect(s.calls, contains('guess g 2'));
    expect(find.text('Not quite. Figure 5-1, p.\u00A0113'), findsOneWidget);
    expect(find.textContaining('producer sends', findRichText: true), findsOneWidget);
    await t.tap(find.textContaining('… more', findRichText: true));
    await t.pumpAndSettle();
    expect(find.text('“${_said.join(' ')}”'), findsOneWidget);
    await expectLater(find.byType(FeedScreen), matchesGoldenFile('goldens/feed_guess.png'));
    await t.tap(find.byType(PictureFrame));
    await t.pumpAndSettle();
    expect(asked, contains(4));
    await end(t);
  });

  testWidgets('the menu hides a picture; the book’s own can’t be “wrong”', (t) async {
    final s = FakeAppState(services, pictures: [_picture('x')]);
    await show(t, s);
    await t.tap(find.byTooltip('More options'));
    await t.pumpAndSettle();
    expect(find.text('This is wrong'), findsNothing);
    await t.tap(find.text('Hide this picture'));
    await t.pumpAndSettle();
    expect(s.calls, contains('hide x'));
    expect(find.byType(PictureCard), findsNothing);
    await end(t);
  });

  testWidgets('three seconds on screen count as seen', (t) async {
    final s = FakeAppState(services, pictures: [_picture('x')]);
    await show(t, s);
    await t.pump(const Duration(seconds: 4));
    expect(s.calls, contains('seen x'));
    await end(t);
  });

  testWidgets('a reel with a picture waits for its lesson, then shows the picture in the feed', (t) async {
    final s = FakeAppState(services, feed: [fpost('a', body: 'Short.')], reels: [_picture('r', reel: true)], books: [row('ready')]);
    await show(t, s);
    expect(find.byType(ReelCard), findsNothing); // its lesson is still unread
    s.feed = [for (final f in s.feed) f.copyWith(seen: true)];
    await end(t);
    await show(t, s);
    expect(find.byType(ReelCard), findsOneWidget);
    await expectLater(find.byType(FeedScreen), matchesGoldenFile('goldens/feed_picture_reel.png'));
    await end(t);
  });

  testWidgets('the reel keeps the picture on screen while its sentences go by', (t) async {
    final n = FakeNarrator();
    final s = FakeAppState(services, reels: [_picture('r', reel: true)]);
    await show(t, s, ReelsScreen(narrator: n));
    expect(n.said.single.$1, _said.first);
    expect(find.byType(PictureFrame), findsOneWidget);
    expect(find.textContaining('Figure 5-1, p.\u00A0113'), findsOneWidget);
    await expectLater(find.byType(ReelsScreen), matchesGoldenFile('goldens/reel_picture.png'));
    n.finish();
    for (var i = 0; i < 80; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text(_said.last), findsOneWidget);
    expect(find.byType(PictureFrame), findsOneWidget);
    await t.tap(find.byTooltip('Hide this picture'));
    expect(s.calls, contains('hide r'));
    await end(t);
  });

  testWidgets('the thread of an idea has its pictures too', (t) async {
    final s = FakeAppState(services, books: [row('ready')])..threads['k:leader'] = [fpost('a', body: 'Short.'), _picture('x'), _picture('r', reel: true)];
    await show(t, s, const ThreadScreen('k:leader'));
    await t.pump();
    expect(find.byType(PictureBody), findsOneWidget);
    expect(find.byType(ReelTile), findsOneWidget);
    await end(t);
  });

  test('shared as text: the caption, the book’s words and where it is', () {
    expect(postAsText(_picture('x')), 'One write, copied to two followers\n\n${_said.join(' ')}\n\n— Kafka: The Definitive Guide, Figure 5-1, p.\u00A0113');
    expect(postAsText(_picture('x', reel: true)), postAsText(_picture('x')));
  });
}
