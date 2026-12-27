import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/engine/feed_filler.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/feed_screen.dart';
import 'package:intbook/ui/theme.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../support/fake_app_state.dart';

final t0 = DateTime.utc(2026, 12, 11, 12);

FeedItem item(int n, {PostKind kind = PostKind.text, bool adds = false}) => FeedItem(
      post: Post(
        id: 'p$n',
        conceptId: 'k:c$n',
        bookId: 'k',
        kind: kind,
        language: 'en',
        source: SourceLabel.book,
        citations: const [Citation(bookId: 'k', unit: 3, quote: 'q')],
        title: kind == PostKind.carousel ? 'How replication flows' : 'Leaders take every write',
        body: kind == PostKind.carousel
            ? 'Swipe through the path of a write.'
            : 'One replica is the **leader**. Producers send writes to it and followers copy its `log`.\n```\nproducer.send(record);\n```',
        slides: kind == PostKind.carousel
            ? const [
                Slide(
                    caption: 'A producer sends a write to the leader.',
                    diagram: Diagram(nodes: [DiagramNode(id: 'p', label: 'Producer'), DiagramNode(id: 'l', label: 'Leader')], edges: [DiagramEdge(from: 'p', to: 'l')], highlight: {'l'})),
                Slide(caption: 'Followers fetch the new entries.'),
              ]
            : const [],
        adds: adds,
        createdAt: t0,
      ),
      bookTitle: 'Kafka: The Definitive Guide',
      conceptName: 'Leader replica',
      pages: 'p. 112–115',
    );

BookRow row(String status, {bool paused = false}) =>
    BookRow(id: 'k', title: 'Kafka Guide', status: status, paused: paused, chapters: 16, mappedChapters: 3, concepts: 40, seen: 0);

void main() {
  late AppServices services;
  setUp(() async {
    services = await testServices(now: () => t0);
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });
  tearDown(() => services.repo.db.close());

  Widget app(AppState s) =>
      AppScope(state: s, child: MaterialApp(theme: intbookTheme(Brightness.dark), home: const FeedScreen()));

  group('empty states', () {
    testWidgets('no AI key', (t) async {
      await t.pumpWidget(app(FakeAppState(services, provider: false)));
      expect(find.textContaining('Set up an AI key'), findsOneWidget);
    });
    testWidgets('no books', (t) async {
      await t.pumpWidget(app(FakeAppState(services)));
      expect(find.textContaining('Add a book'), findsOneWidget);
    });
    testWidgets('map building', (t) async {
      await t.pumpWidget(app(FakeAppState(services, books: [row('mapping')])));
      expect(find.textContaining('Kafka Guide: 3 of 16 chapters read. Pull down to go on.'), findsOneWidget);
    });
    testWidgets('waiting for quota', (t) async {
      final s = FakeAppState(services, books: [row('ready')])..setLastFill(FillResult(waitingUntil: t0.add(const Duration(hours: 5))));
      await t.pumpWidget(app(s));
      expect(find.textContaining("Today's free quota is used up"), findsOneWidget);
    });
    testWidgets('ready but nothing written yet', (t) async {
      await t.pumpWidget(app(FakeAppState(services, books: [row('ready')])));
      expect(find.textContaining('Pull down'), findsOneWidget);
    });
  });

  testWidgets('text and carousel cards show title, body, slides and the source line', (t) async {
    await t.pumpWidget(app(FakeAppState(services, feed: [item(1), item(2, kind: PostKind.carousel)])));
    expect(find.text('Leaders take every write'), findsOneWidget);
    expect(find.text('Kafka: The Definitive Guide'), findsWidgets);
    expect(find.text('Leader replica · p. 112–115'), findsWidgets);
    await t.scrollUntilVisible(find.text('How replication flows'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('A producer sends a write to the leader.'), findsOneWidget);
    await t.ensureVisible(find.byType(PageView));
    await t.pumpAndSettle();
    await t.drag(find.byType(PageView), const Offset(-600, 0));
    await t.pumpAndSettle();
    expect(find.text('Followers fetch the new entries.'), findsOneWidget);
  });

  testWidgets('Got it marks the post, which stays; a second tap takes it back', (t) async {
    final s = FakeAppState(services, feed: [item(1)]);
    await t.pumpWidget(app(s));
    await t.tap(find.text('Got it'));
    await t.pump();
    expect(s.calls, contains('got p1 true'));
    expect(find.text('Leaders take every write'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    await t.tap(find.text('Got it'));
    await t.pump();
    expect(s.calls, contains('got p1 false'));
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('a post on screen for 3 s is marked seen once', (t) async {
    final s = FakeAppState(services, feed: [item(1), item(2)]);
    await t.pumpWidget(app(s));
    await t.pump(const Duration(seconds: 2));
    expect(s.calls.where((c) => c == 'seen p1'), isEmpty);
    await t.pump(const Duration(seconds: 2));
    expect(s.calls.where((c) => c == 'seen p1'), hasLength(1));
  });

  testWidgets('a post scrolled away after 1 s is not marked seen', (t) async {
    final s = FakeAppState(services, feed: [for (var i = 1; i <= 8; i++) item(i)]);
    await t.pumpWidget(app(s));
    await t.pump(const Duration(seconds: 1));
    await t.drag(find.byType(Scrollable).first, const Offset(0, -3000));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 4));
    expect(s.calls, isNot(contains('seen p1')));
  });

  testWidgets('save toggles and This is wrong stores a note', (t) async {
    final s = FakeAppState(services, feed: [item(1)]);
    await t.pumpWidget(app(s));
    await t.tap(find.byTooltip('Save'));
    await t.pump();
    expect(s.calls, contains('save p1'));
    await t.tap(find.byTooltip('More options'));
    await t.pumpAndSettle();
    await t.tap(find.text('This is wrong'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'wrong page');
    await t.tap(find.text('Send'));
    await t.pumpAndSettle();
    expect(s.calls, contains('flag p1 wrong page'));
    expect(find.text('Rewritten from the book.'), findsOneWidget); // the result, in a snackbar
  });

  testWidgets('adds posts carry the badge', (t) async {
    await t.pumpWidget(app(FakeAppState(services, feed: [item(1, adds: true)])));
    expect(find.text('What this book adds'), findsOneWidget);
  });

  for (final (name, kind) in [('text', PostKind.text), ('carousel', PostKind.carousel)]) {
    testWidgets('$name card golden', (t) async {
      t.view.physicalSize = const Size(1080, 2340);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(app(FakeAppState(services, feed: [item(1, kind: kind)])));
      await expectLater(find.byType(FeedScreen), matchesGoldenFile('goldens/feed_$name.png'));
    });
  }
}
