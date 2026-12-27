import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/engine/feed_filler.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/feed_screen.dart';
import 'package:intbook/ui/library_screen.dart';
import 'package:intbook/ui/reels_screen.dart';
import 'package:intbook/ui/theme.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../support/fake_app_state.dart';
import '../support/fake_narrator.dart';
import 'feed_screen_test.dart' show item, t0;

/// Phone test 2026-12-25: "it all stays still, like pictures". A waiting screen says what is going on.
void main() {
  late AppServices services;
  late DateTime now;
  setUp(() async {
    now = t0;
    services = await testServices(now: () => now);
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });
  tearDown(() => services.repo.db.close());

  Widget app(AppState s, [Widget home = const FeedScreen()]) =>
      AppScope(state: s, child: ListenableBuilder(listenable: s, builder: (_, _) => MaterialApp(theme: intbookTheme(Brightness.light), home: home)));

  const books = [BookRow(id: 'k', title: 'Defense in Depth', status: 'mapping', paused: false, chapters: 337, mappedChapters: 234, concepts: 300, seen: 0)];
  List<ComingUp> soon(int n) => [
        for (var i = 1; i <= n; i++) ComingUp(id: 'k:c$i', name: 'Idea $i', summary: 'What idea $i means.', source: 'Defense in Depth · p. $i')
      ];
  FakeAppState waiting({String trouble = ''}) => FakeAppState(services, books: books)
    ..filling = true
    ..stage = FillStage(FillStep.writing, detail: 'Layered defense', others: 2, trouble: trouble)
    ..stageSince = t0
    ..comingUp = soon(12);

  testWidgets('the empty feed shows the step, a running clock and ideas to read', (t) async {
    await t.pumpWidget(app(waiting()));
    expect(find.text('Writing your first post'), findsOneWidget);
    expect(find.text('“Layered defense” and 2 more'), findsOneWidget);
    expect(find.textContaining('234 of 337 chapters read'), findsOneWidget);
    expect(find.text('0 s'), findsOneWidget);
    now = now.add(const Duration(seconds: 7));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('7 s'), findsOneWidget);
    expect(find.textContaining('slow right now'), findsNothing);
    now = now.add(const Duration(seconds: 60));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('1:07'), findsOneWidget);
    expect(find.textContaining('slow right now'), findsOneWidget);
    expect(find.text('What idea 1 means.'), findsOneWidget);
    await t.drag(find.byType(Scrollable).first, const Offset(0, -3000));
    await t.pump();
    expect(find.text('What idea 12 means.'), findsOneWidget);
  });

  testWidgets('waiting golden', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    now = t0.add(const Duration(seconds: 9));
    final s = waiting()
      ..comingUp = const [
        ComingUp(id: 'a', name: 'Defense in depth', summary: 'Layer several controls so that one failure does not expose the asset.', source: 'Defense in Depth · p. 6'),
        ComingUp(id: 'b', name: 'Uniform protection', summary: 'Every system gets the same level of protection, whatever its value.', source: 'Defense in Depth · p. 11'),
        ComingUp(id: 'c', name: 'Protected enclaves', summary: 'Parts of the network that need more protection are separated from the rest.', source: 'Defense in Depth · p. 14'),
      ];
    await t.pumpWidget(app(s));
    await t.pump(const Duration(milliseconds: 500));
    await expectLater(find.byType(FeedScreen), matchesGoldenFile('goldens/waiting.png'));
  });

  testWidgets('a failure shows while the app works on, not only at the end', (t) async {
    await t.pumpWidget(app(waiting(trouble: 'Gemini error 503: overloaded')));
    expect(find.textContaining('Gemini error 503: overloaded'), findsOneWidget);
  });

  testWidgets('Reels and Library say the same', (t) async {
    for (final home in [ReelsScreen(narrator: FakeNarrator()), const LibraryScreen()]) {
      await t.pumpWidget(app(waiting(), home));
      expect(find.text('Writing your first post'), findsOneWidget);
    }
  });

  // Phone test 2026-12-27: a line that never stopped moving made the reader nervous.
  Finder endless() => find.byWidgetPredicate((w) => w is ProgressIndicator && w.value == null);

  testWidgets('with posts to read, nothing on the feed says loading', (t) async {
    await t.pumpWidget(app(waiting()..feed = [for (var i = 1; i <= 8; i++) item(i)]));
    expect(find.text('Leaders take every write'), findsWidgets);
    expect(endless(), findsNothing);
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('with nothing to read, one spinner says it, not two', (t) async {
    await t.pumpWidget(app(waiting()));
    expect(endless(), findsOneWidget);
  });

  testWidgets('with posts to read, Library says it calmly: no spinner, no clock', (t) async {
    final s = waiting()..feed = [item(1)];
    now = t0.add(const Duration(minutes: 3));
    await t.pumpWidget(app(s, const LibraryScreen()));
    expect(find.text('Writing new posts'), findsOneWidget);
    expect(find.textContaining('Keep reading'), findsOneWidget);
    expect(find.text('3:00'), findsNothing);
    expect(find.textContaining('slow right now'), findsNothing);
    expect(endless(), findsNothing);
    // Everything read: the reader is waiting again.
    s.feed = [item(1).copyWith(seen: true)];
    s.notifyListeners();
    await t.pump();
    expect(find.text('3:00'), findsOneWidget);
    expect(endless(), findsOneWidget);
  });

  testWidgets('calm library golden', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(waiting()..feed = [item(1)], const LibraryScreen()));
    await expectLater(find.byType(LibraryScreen), matchesGoldenFile('goldens/library_writing.png'));
  });

  testWidgets('a stopped app offers a button', (t) async {
    final s = FakeAppState(services, books: books)..setLastFill(const FillResult(errors: ['ProviderError(503): overloaded']));
    await t.pumpWidget(app(s));
    await t.tap(find.text('Try now'));
    expect(s.calls, contains('fill'));
  });

  testWidgets('ideas follow the last post, and the end of the posts still asks for more', (t) async {
    final s = FakeAppState(services, feed: [for (var i = 1; i <= 4; i++) item(i)])..comingUp = soon(comingUpAfterPosts);
    await t.pumpWidget(app(s));
    await t.drag(find.byType(Scrollable).first, const Offset(0, -900));
    await t.pump(const Duration(seconds: 1));
    expect(s.calls, contains('near end'));
    await t.drag(find.byType(Scrollable).first, const Offset(0, -6000));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Idea 8'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
  });
}
