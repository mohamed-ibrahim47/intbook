import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/feed_screen.dart';
import 'package:intbook/ui/theme.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../support/fake_app_state.dart';
import 'feed_screen_test.dart' show item, t0;

FeedItem check({int? answered}) => FeedItem(
      post: Post(
        id: 'q1',
        conceptId: 'k:isr',
        bookId: 'k',
        kind: PostKind.quiz,
        language: 'en',
        source: SourceLabel.book,
        citations: const [Citation(bookId: 'k', unit: 3, quote: 'q')],
        title: 'In-sync replicas',
        body: '',
        quiz: const Quiz(
            question: 'When does the leader drop a follower from the ISR?',
            options: ['When it restarts', 'When it lags too long', 'Every 30 seconds'],
            answer: 1,
            explanation: 'A follower that has not caught up within replica.lag.time.max.ms is removed.'),
        createdAt: t0,
      ),
      bookTitle: 'Kafka: The Definitive Guide',
      conceptName: 'In-sync replicas',
      pages: 'p. 114',
      answered: answered,
    );

void main() {
  late AppServices services;
  setUp(() async {
    services = await testServices(now: () => t0);
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });
  tearDown(() => services.repo.db.close());

  Widget app(AppState s) => AppScope(state: s, child: MaterialApp(theme: intbookTheme(Brightness.dark), home: const FeedScreen()));

  testWidgets('checks come first, then posts', (t) async {
    await t.pumpWidget(app(FakeAppState(services, feed: [item(1)], checks: [check()])));
    final q = t.getTopLeft(find.text('When does the leader drop a follower from the ISR?'));
    final p = t.getTopLeft(find.text('Leaders take every write'));
    expect(q.dy, lessThan(p.dy));
    expect(find.textContaining('QUICK CHECK'), findsOneWidget);
    await t.pumpWidget(const SizedBox()); // cancels the post's 3 s seen timer
  });

  testWidgets('tapping an option answers it', (t) async {
    final s = FakeAppState(services, checks: [check()]);
    await t.pumpWidget(app(s));
    await t.tap(find.text('When it lags too long'));
    await t.pump();
    expect(s.calls, contains('answer q1 1'));
    expect(find.text('Correct'), findsOneWidget);
    expect(find.textContaining('replica.lag.time.max.ms'), findsOneWidget);
    await t.tap(find.text('Continue'));
    await t.pump();
    expect(s.calls, contains('dismiss-check q1'));
  });

  testWidgets('a wrong answer says so and shows the right one', (t) async {
    await t.pumpWidget(app(FakeAppState(services, checks: [check(answered: 0)])));
    expect(find.text('Not quite'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget); // on the right option
    expect(find.byIcon(Icons.cancel), findsOneWidget); // on the chosen one
  });

  testWidgets('a wrong answer uses the theme error colour, not the crimson accent', (t) async {
    await t.pumpWidget(app(FakeAppState(services, checks: [check(answered: 0)])));
    final error = intbookTheme(Brightness.dark).colorScheme.error;
    expect(t.widget<Icon>(find.byIcon(Icons.cancel)).color, error);
    expect(t.widget<Text>(find.text('Not quite')).style!.color, error);
  });

  testWidgets('quiz golden', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(FakeAppState(services, checks: [check(answered: 1)])));
    await expectLater(find.byType(FeedScreen), matchesGoldenFile('goldens/quiz.png'));
  });
}
