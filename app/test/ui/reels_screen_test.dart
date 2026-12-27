import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/reels_screen.dart';
import 'package:intbook/ui/shell.dart';
import 'package:intbook/ui/theme.dart';

import '../support/fake_app_state.dart';
import '../support/fake_narrator.dart';
import 'feed_screen_test.dart' show t0;

const _diagram = Diagram(
    nodes: [DiagramNode(id: 'l', label: 'Leader'), DiagramNode(id: 'f1', label: 'F1'), DiagramNode(id: 'f3', label: 'F3')],
    edges: [DiagramEdge(from: 'l', to: 'f1'), DiagramEdge(from: 'l', to: 'f3')],
    highlight: {'f3'});

FeedItem reel(int n, {String language = 'en', String? caption}) => FeedItem(
      post: Post(
        id: 'r$n',
        conceptId: 'k:c$n',
        bookId: 'k',
        kind: PostKind.reel,
        language: language,
        source: SourceLabel.book,
        citations: const [Citation(bookId: 'k', unit: 3, quote: 'q')],
        title: 'How the ISR shrinks',
        body: '',
        scenes: [
          ReelScene(caption: caption ?? 'Followers copy the leader.', narration: 'r$n scene 1', diagram: _diagram),
          ReelScene(caption: "F3 hasn't caught up for 30 seconds, so the leader drops it from the ISR.", narration: 'r$n scene 2', diagram: _diagram),
        ],
        createdAt: t0,
      ),
      bookTitle: 'Kafka: The Definitive Guide',
      conceptName: 'In-sync replicas',
      pages: 'p. 112–115',
    );

void main() {
  late AppServices services;
  setUp(() async => services = await testServices(now: () => t0));
  tearDown(() => services.repo.db.close());

  Widget app(AppState s, Widget home) => AppScope(state: s, child: MaterialApp(theme: intbookTheme(Brightness.dark), home: home));

  /// The player ticks every 100 ms, so pumpAndSettle never settles: step the clock instead.
  Future<void> step(WidgetTester t, Duration d) async {
    for (var left = d; left > Duration.zero; left -= const Duration(milliseconds: 100)) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> end(WidgetTester t) => t.pumpWidget(const SizedBox()); // disposes players and their timers

  testWidgets('the first reel speaks its first scene', (t) async {
    final n = FakeNarrator();
    await t.pumpWidget(app(FakeAppState(services, reels: [reel(1), reel(2)]), ReelsScreen(narrator: n)));
    await t.pump();
    expect(n.said.map((s) => s.$1), ['r1 scene 1']);
    expect(n.said.single.$2, 'en');
    expect(find.text('Followers copy the leader.'), findsOneWidget);
    await end(t);
  });

  testWidgets('swiping up stops the old voice before the next reel speaks', (t) async {
    final n = FakeNarrator();
    await t.pumpWidget(app(FakeAppState(services, reels: [reel(1), reel(2)]), ReelsScreen(narrator: n)));
    await t.pump();
    await t.fling(find.byType(PageView), const Offset(0, -500), 1500);
    await step(t, const Duration(seconds: 1));
    expect(n.stops, greaterThanOrEqualTo(1));
    expect(n.said.last.$1, 'r2 scene 1');
    await end(t);
  });

  testWidgets('leaving the tab stops the voice and nothing is marked seen later', (t) async {
    final n = FakeNarrator();
    final s = FakeAppState(services, reels: [reel(1)]);
    await t.pumpWidget(app(
        s, HomeShell(initial: 1, tabs: [const Text('feed'), ReelsScreen(narrator: n), const Text('map'), const Text('lib')])));
    await step(t, const Duration(seconds: 1));
    await t.tap(find.text('Feed'));
    await t.pump();
    expect(n.stops, greaterThanOrEqualTo(1));
    n.finish();
    await step(t, const Duration(seconds: 10));
    expect(s.calls.where((c) => c.startsWith('seen')), isEmpty);
    await end(t);
  });

  testWidgets('I-3: leaving and coming back resumes the current scene, not 0:00', (t) async {
    final n = FakeNarrator(voice: false);
    await t.pumpWidget(app(FakeAppState(services, reels: [reel(1)]),
        HomeShell(initial: 1, tabs: [const Text('feed'), ReelsScreen(narrator: n), const Text('map'), const Text('lib')])));
    await step(t, const Duration(milliseconds: 2800));
    expect(n.said.map((s) => s.$1), ['r1 scene 1', 'r1 scene 2']);
    await t.tap(find.text('Feed'));
    await t.pump();
    await t.tap(find.text('Reels'));
    await step(t, const Duration(milliseconds: 300));
    expect(n.said.map((s) => s.$1), ['r1 scene 1', 'r1 scene 2', 'r1 scene 2']);
    await end(t);
  });

  testWidgets('I-3: the mute button does not restart the reel', (t) async {
    final n = FakeNarrator(voice: false);
    final s = FakeAppState(services, reels: [reel(1)]);
    await t.pumpWidget(app(s, ReelsScreen(narrator: n)));
    await step(t, const Duration(milliseconds: 2800));
    await t.tap(find.byTooltip('Mute'));
    await t.pump();
    await t.tap(find.byTooltip('Unmute'));
    await step(t, const Duration(milliseconds: 300));
    expect(n.said.where((x) => x.$1 == 'r1 scene 1'), hasLength(1));
    await end(t);
  });

  testWidgets('half watched marks the reel seen once', (t) async {
    final s = FakeAppState(services, reels: [reel(1)]);
    await t.pumpWidget(app(s, ReelsScreen(narrator: FakeNarrator(voice: false))));
    await step(t, const Duration(seconds: 2));
    expect(s.calls.where((c) => c == 'seen r1'), isEmpty);
    await step(t, const Duration(seconds: 4));
    expect(s.calls.where((c) => c == 'seen r1'), hasLength(1));
    await end(t);
  });

  testWidgets('side actions: got it, save, wrong, mute', (t) async {
    final n = FakeNarrator();
    final s = FakeAppState(services, reels: [reel(1), reel(2)]);
    await t.pumpWidget(app(s, ReelsScreen(narrator: n)));
    await t.pump();
    await t.tap(find.byTooltip('Save'));
    await t.pump();
    expect(s.calls, contains('save r1'));
    await t.tap(find.byTooltip('Mute'));
    await t.pump();
    expect(s.calls, contains('mute true'));
    expect(find.text('🔇 muted', findRichText: true), findsNothing); // label lives inside the status line
    expect(find.textContaining('🔇 muted'), findsOneWidget);
    await t.tap(find.byTooltip('Unmute'));
    await t.pump();
    expect(s.calls, contains('mute false'));
    await t.tap(find.byTooltip('This is wrong'));
    await step(t, const Duration(milliseconds: 500));
    await t.enterText(find.byType(TextField), 'wrong diagram');
    await t.tap(find.text('Send'));
    await step(t, const Duration(milliseconds: 500));
    expect(s.calls, contains('flag r1 wrong diagram'));
    await t.tap(find.byTooltip('Got it'));
    await step(t, const Duration(seconds: 1));
    expect(s.calls, contains('got r1 true'));
    expect(n.said.last.$1, 'r2 scene 1'); // Got it moves on to the next reel
    await end(t);
  });

  testWidgets('a very long caption fits without overflow', (t) async {
    final long = List.filled(400, 'word').join(' ');
    await t.pumpWidget(app(FakeAppState(services, reels: [reel(1, caption: long)]), ReelsScreen(narrator: FakeNarrator())));
    await t.pump();
    expect(t.takeException(), isNull);
    await end(t);
  });

  testWidgets('an Arabic reel speaks Arabic and its caption reads right to left', (t) async {
    final n = FakeNarrator();
    await t.pumpWidget(app(FakeAppState(services, reels: [reel(1, language: 'ar', caption: 'المتابعون ينسخون القائد')]), ReelsScreen(narrator: n)));
    await t.pump();
    expect(n.said.single.$2, 'ar');
    final dir = t.widget<Directionality>(find.ancestor(of: find.text('المتابعون ينسخون القائد'), matching: find.byType(Directionality)).first);
    expect(dir.textDirection, TextDirection.rtl);
    await end(t);
  });

  testWidgets('no reels yet', (t) async {
    await t.pumpWidget(app(FakeAppState(services), ReelsScreen(narrator: FakeNarrator())));
    expect(find.text('No reels yet'), findsOneWidget);
  });

  for (final lang in ['en', 'ar']) {
    testWidgets('reel golden ($lang)', (t) async {
      t.view.physicalSize = const Size(1080, 2340);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(app(FakeAppState(services, reels: [reel(1, language: lang)]),
          TabActive(active: false, child: ReelsScreen(narrator: FakeNarrator()))));
      await t.pump();
      await expectLater(find.byType(ReelsScreen), matchesGoldenFile('goldens/reel_$lang.png'));
    });
  }
}
