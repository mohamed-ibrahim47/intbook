import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/engine/feed_filler.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/diagram_view.dart';
import 'package:intbook/ui/feed_screen.dart';
import 'package:intbook/ui/theme.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../support/fake_app_state.dart';
import 'feed_screen_test.dart' show item, row, t0;

void main() {
  late AppServices services;
  setUp(() async {
    services = await testServices(now: () => t0);
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });
  tearDown(() => services.repo.db.close());

  Widget app(AppState s, {double scale = 1}) => AppScope(
      state: s,
      child: MaterialApp(
          theme: intbookTheme(Brightness.dark),
          home: MediaQuery(data: MediaQueryData(textScaler: TextScaler.linear(scale), size: const Size(360, 780)), child: const FeedScreen())));

  testWidgets('C1: an auto-seen card stays on screen, marked Seen', (t) async {
    final s = FakeAppState(services, feed: [item(1)]);
    await t.pumpWidget(app(s));
    await t.pump(const Duration(seconds: 4));
    expect(s.calls, contains('seen p1'));
    await t.pump(const Duration(seconds: 5));
    expect(find.text('Leaders take every write'), findsOneWidget);
    expect(find.text('Seen'), findsOneWidget);
  });

  testWidgets('C1: Got it dismisses; pulling down calls pull', (t) async {
    final s = FakeAppState(services, feed: [item(1)]);
    await t.pumpWidget(app(s));
    await t.tap(find.text('Got it'));
    await t.pump();
    expect(s.calls, contains('dismiss p1'));
    s.calls.clear();
    await t.pumpWidget(app(FakeAppState(services, feed: [item(2)])..calls.clear()));
    final s2 = AppScope.of(t.element(find.byType(FeedScreen))) as FakeAppState;
    await t.fling(find.byType(Scrollable).first, const Offset(0, 400), 1000);
    await t.pumpAndSettle();
    expect(s2.calls, contains('pull'));
  });

  testWidgets('I4: a failed fill shows its reason', (t) async {
    final s = FakeAppState(services, books: [row('ready')])..setLastFill(const FillResult(keyRejected: true, errors: ['x']));
    await t.pumpWidget(app(s));
    expect(find.textContaining('refused the API key'), findsOneWidget);
  });

  testWidgets('I3: a long slide caption at 1.5x text fits without overflow', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final base = item(1, kind: PostKind.carousel);
    final long = Post.fromJson({
      ...base.post.toJson(),
      'slides': [
        {
          'caption': 'A producer sends a write to the leader, which appends it to its log, waits for the in-sync followers '
              'to fetch it, and only then tells the producer that the write is committed and safe.',
          'diagram': base.post.slides.first.diagram!.toJson(),
        },
        {'caption': 'Followers fetch.'},
      ],
    });
    await t.pumpWidget(app(FakeAppState(services, feed: [FeedItem(post: long, bookTitle: 'B', conceptName: 'C', pages: 'p. 1')]), scale: 1.5));
    expect(t.takeException(), isNull);
  });

  testWidgets('I3: the diagram lays out in the height it is given', (t) async {
    final d = item(1, kind: PostKind.carousel).post.slides.first.diagram!;
    await t.pumpWidget(MaterialApp(
        theme: intbookTheme(Brightness.dark),
        home: Scaffold(body: Align(alignment: Alignment.topLeft, child: SizedBox(width: 300, height: 110, child: DiagramView(d))))));
    final box = t.getRect(find.byType(DiagramView));
    expect(box.height, 110);
    for (final label in ['Producer', 'Leader']) {
      expect(t.getRect(find.text(label)).bottom, lessThanOrEqualTo(box.bottom));
    }
  });
}
