import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/book_figures.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/import/epub_extractor.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/book_figure.dart';
import 'package:intbook/ui/book_page_screen.dart';
import 'package:intbook/ui/diagram_view.dart';
import 'package:intbook/ui/feed_screen.dart';
import 'package:intbook/ui/post_style.dart';
import 'package:intbook/ui/theme.dart';
import 'package:pdfrx/pdfrx.dart' show PdfRect;
import 'package:visibility_detector/visibility_detector.dart';

import '../support/fake_app_state.dart';
import 'feed_screen_test.dart' show row, t0;
import 'quiz_card_test.dart' show check;
import 'social_feed_test.dart' show flow, fpost;

/// A drawing made here (no book's figure is kept in the repository).
Future<Uint8List> drawing() async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec)..drawColor(Colors.white, BlendMode.src);
  final line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4
    ..color = Colors.black;
  c.drawRect(const Rect.fromLTWH(40, 160, 200, 80), line);
  for (final y in [60.0, 260.0]) {
    c
      ..drawRect(Rect.fromLTWH(500, y, 200, 80), Paint()..color = const Color(0xFFB3D4EA))
      ..drawRect(Rect.fromLTWH(500, y, 200, 80), line)
      ..drawLine(const Offset(240, 200), Offset(500, y + 40), line);
  }
  final png = await (await rec.endRecording().toImage(740, 400)).toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

void main() {
  late AppServices services;
  late Directory dir;
  late File image;
  setUp(() async {
    services = await testServices(now: () => t0);
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    dir = Directory.systemTemp.createTempSync('page');
    image = File('${dir.path}/f.png')..writeAsBytesSync(await drawing());
  });
  tearDown(() async {
    pdfView = defaultPdfView;
    readSection = defaultReadSection;
    await services.repo.db.close();
    dir.deleteSync(recursive: true);
  });

  Widget app(AppState s) => AppScope(state: s, child: MaterialApp(debugShowCheckedModeBanner: false, theme: intbookTheme(Brightness.dark), home: const FeedScreen()));
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
  }

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(milliseconds: 400));
  }

  /// Records what the PDF viewer is asked to show.
  List<String> watchPdf() {
    final asked = <String>[];
    pdfView = (path, unit, quotes, onPage) {
      asked.add('$path $unit $quotes');
      return TextButton(onPressed: () => onPage(unit + 1), child: const Text('the page'));
    };
    return asked;
  }

  PostFigure figure() => PostFigure(path: image.path, width: 740, height: 400, caption: 'Figure 5-1. The leader sends its log to every follower', unit: 4, page: 'p. 113');

  testWidgets('a tap on the page number opens the book there, with the quote to mark', (t) async {
    phone(t);
    final asked = watchPdf();
    await t.pumpWidget(app(FakeAppState(services, feed: [fpost('a')], books: [row('ready')])..files['k'] = 'k.pdf'));
    await t.tap(find.textContaining('p. 112', findRichText: true));
    await t.pumpAndSettle();
    expect(asked.first, 'k.pdf 3 {3: [q]}');
    expect(find.text('Kafka: The Definitive Guide'), findsOneWidget);
    expect(find.text('p. 112'), findsOneWidget);
    await t.tap(find.text('the page')); // turning the page changes the number on top
    await t.pumpAndSettle();
    expect(find.text('p. 113'), findsOneWidget);
    await end(t);
  });

  testWidgets('the name above the page number opens it as well: the number alone is too small for a thumb', (t) async {
    phone(t);
    final asked = watchPdf();
    await t.pumpWidget(app(FakeAppState(services, feed: [fpost('a')], books: [row('ready')])..files['k'] = 'k.pdf'));
    await t.tap(find.text('Kafka: The Definitive Guide'));
    await t.pumpAndSettle();
    expect(asked, isNotEmpty);
    await end(t);
  });

  testWidgets('the menu opens it too', (t) async {
    phone(t);
    final asked = watchPdf();
    await t.pumpWidget(app(FakeAppState(services, feed: [fpost('a')])..files['k'] = 'k.pdf'));
    await t.tap(find.byTooltip('More options'));
    await t.pumpAndSettle();
    await t.tap(find.text('Open the page in the book'));
    await t.pumpAndSettle();
    expect(asked, isNotEmpty);
    await end(t);
  });

  testWidgets('a quick check does not lead to its answer from the header', (t) async {
    phone(t);
    final asked = watchPdf();
    await t.pumpWidget(app(FakeAppState(services, checks: [check()])..files['k'] = 'k.pdf'));
    final link = find.byWidgetPredicate((w) => w is Semantics && w.properties.hint == 'Opens this page of the book');
    expect(link, findsNothing);
    await t.tap(find.text(check().post.quiz!.options.first));
    await t.pumpAndSettle();
    expect(asked, isEmpty);
    await t.ensureVisible(link);
    await t.tap(link);
    await t.pumpAndSettle();
    expect(asked, isNotEmpty);
    await end(t);
  });

  testWidgets('a book whose file is gone says so', (t) async {
    phone(t);
    await t.pumpWidget(app(FakeAppState(services, feed: [fpost('a')])));
    await t.tap(find.textContaining('p. 112', findRichText: true));
    await t.pumpAndSettle();
    expect(find.text('The book is not here'), findsOneWidget);
    await end(t);
  });

  testWidgets('an EPUB opens its section: text with the quote marked, and pictures', (t) async {
    phone(t);
    final bytes = image.readAsBytesSync();
    readSection = (path, unit) async => [const EpubPart.text('Every partition has a queue of records.'), EpubPart.image(bytes), const EpubPart.text('End.')];
    await t.pumpWidget(app(FakeAppState(services, feed: [fpost('a')])..files['k'] = 'k.epub'));
    await t.tap(find.textContaining('p. 112', findRichText: true));
    await t.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    final text = t.widget<Text>(find.byWidgetPredicate((w) => w is Text && (w.textSpan?.toPlainText().startsWith('Every partition has') ?? false)).last);
    final marked = [for (final s in (text.textSpan! as TextSpan).children!) if (s.style?.backgroundColor != null) (s as TextSpan).text];
    expect(marked, ['q']);
    await end(t);
  });

  testWidgets('a figure from the book stands under its post instead of a drawing; a tap opens its page', (t) async {
    phone(t);
    final asked = watchPdf();
    final s = FakeAppState(services, feed: [fpost('a', diagram: flow), fpost('b', diagram: flow)], books: [row('ready')])
      ..files['k'] = 'k.pdf'
      ..figures['a'] = figure();
    // Loaded before the card asks for it: a load that starts on the test's clock never ends.
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => precacheImage(FileImage(image), t.element(find.byType(SizedBox))));
    await t.pumpWidget(app(s));
    await t.pump();
    expect(find.byType(BookFigureCard), findsOneWidget);
    expect(find.byType(DiagramView), findsOneWidget); // only the other post's
    expect(find.text('Figure 5-1. The leader sends its log to every follower · p.\u00A0113'), findsOneWidget);
    await expectLater(find.byType(FeedScreen), matchesGoldenFile('goldens/feed_figure.png'));
    await t.tap(find.byType(BookFigureCard));
    await t.pump(const Duration(milliseconds: 400)); // a double tap would be "Got it"
    await t.pumpAndSettle();
    expect(asked.first, startsWith('k.pdf 4'));
    await end(t);
  });

  testWidgets('a figure found while the post is on screen does not move it', (t) async {
    phone(t);
    final s = FakeAppState(services, feed: [fpost('a')]);
    await t.pumpWidget(app(s));
    s
      ..figures['a'] = figure()
      ..notifyListeners();
    await t.pump();
    expect(find.byType(BookFigureCard), findsNothing);
    await end(t);
  });

  test('a lesson with a figure is never drawn in large type as well', () {
    for (var i = 0; i < 40; i++) {
      expect(lookOf(fpost('lesson$i').post, figure: true), PostLook.text);
    }
  });

  test('the mark covers a quote line by line', () {
    final chars = [
      for (var i = 0; i < 3; i++) PdfRect(100.0 + i * 10, 700, 108.0 + i * 10, 690),
      const PdfRect(0, 0, 0, 0), // a line break
      for (var i = 0; i < 2; i++) PdfRect(40.0 + i * 10, 686, 48.0 + i * 10, 676),
    ];
    expect(markedLines(chars), const [PdfRect(100, 700, 128, 690), PdfRect(40, 686, 58, 676)]);
  });
}
