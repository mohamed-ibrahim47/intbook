import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/engine/feed_filler.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/feed_screen.dart';
import 'package:intbook/ui/reels_screen.dart';
import 'package:intbook/ui/theme.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../support/fake_app_state.dart';
import '../support/fake_narrator.dart';
import 'feed_screen_test.dart' show item, t0;
import 'reels_screen_test.dart' show reel;

void main() {
  late AppServices services;
  setUp(() async {
    services = await testServices(now: () => t0);
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });
  tearDown(() => services.repo.db.close());

  Widget app(AppState s, [Widget home = const FeedScreen()]) =>
      AppScope(state: s, child: MaterialApp(theme: intbookTheme(Brightness.dark), home: home));
  Future<void> toEnd(WidgetTester t) async {
    await t.drag(find.byType(Scrollable).first, const Offset(0, -6000));
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('scrolling near the end asks for more', (t) async {
    final s = FakeAppState(services, feed: [for (var i = 1; i <= 4; i++) item(i)]);
    await t.pumpWidget(app(s));
    expect(s.calls, isNot(contains('near end')));
    await toEnd(t);
    expect(s.calls, contains('near end'));
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('the end says more is being written', (t) async {
    final s = FakeAppState(services, feed: [item(1)])..filling = true;
    await t.pumpWidget(app(s));
    await toEnd(t);
    expect(find.textContaining('Writing more'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('the end shows a failure, the next try and a button', (t) async {
    final s = FakeAppState(services, feed: [item(1)])
      ..setLastFill(const FillResult(errors: ['ProviderError(503): Gemini error 503: overloaded']))
      ..retryAt = t0.add(const Duration(minutes: 2));
    await t.pumpWidget(app(s));
    await toEnd(t);
    expect(find.textContaining('Next try at'), findsOneWidget);
    await t.tap(find.text('Try now'));
    expect(s.calls, contains('fill'));
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('finished books say so', (t) async {
    await t.pumpWidget(app(FakeAppState(services)..setLastFill(const FillResult(exhausted: true))..books = const [
      BookRow(id: 'k', title: 'K', status: 'ready', paused: false, chapters: 1, mappedChapters: 1, concepts: 1, seen: 1)
    ]));
    expect(find.text('All caught up'), findsOneWidget);
  });

  testWidgets('after the last reel comes the same message', (t) async {
    final s = FakeAppState(services, reels: [reel(1)])..filling = true;
    await t.pumpWidget(app(s, ReelsScreen(narrator: FakeNarrator())));
    await t.pump();
    await t.fling(find.byType(PageView), const Offset(0, -500), 1500);
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('Writing more'), findsOneWidget);
    expect(s.calls, contains('near end reels'));
    await t.pumpWidget(const SizedBox());
  });
}
