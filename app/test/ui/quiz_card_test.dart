import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/feed_screen.dart';
import 'package:intbook/ui/quiz_card.dart';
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

  testWidgets('a check comes after the first post', (t) async {
    await t.pumpWidget(app(FakeAppState(services, feed: [item(1)], checks: [check()])));
    final q = t.getTopLeft(find.text('When does the leader drop a follower from the ISR?'));
    final p = t.getTopLeft(find.text('Leaders take every write'));
    expect(p.dy, lessThan(q.dy));
    expect(find.text('Quick check'), findsOneWidget);
    await t.pumpWidget(const SizedBox()); // cancels the post's 3 s seen timer
  });

  testWidgets('tapping an option answers it', (t) async {
    final s = FakeAppState(services, checks: [check()]);
    await t.pumpWidget(app(s));
    await t.tap(find.text('When it lags too long'));
    await t.pump();
    expect(s.calls, contains('answer q1 1'));
    expect(find.textContaining('Right.'), findsOneWidget);
    expect(find.textContaining('replica.lag.time.max.ms'), findsOneWidget);
    await t.tap(find.text('Every 30 seconds'), warnIfMissed: false);
    await t.pump();
    expect(s.calls.where((c) => c.startsWith('answer')), hasLength(1)); // one answer per check
  });

  testWidgets('a wrong answer says so and shows the right one', (t) async {
    await t.pumpWidget(app(FakeAppState(services, checks: [check(answered: 0)])));
    expect(find.text('Not quite.'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsOneWidget); // on the right option
    expect(find.byIcon(Icons.cancel), findsOneWidget); // on the chosen one
  });

  testWidgets('a wrong answer uses the theme error colour', (t) async {
    await t.pumpWidget(app(FakeAppState(services, checks: [check(answered: 0)])));
    final error = intbookTheme(Brightness.dark).colorScheme.error;
    expect(t.widget<Icon>(find.byIcon(Icons.cancel)).color, error);
    expect(t.widget<Text>(find.text('Not quite.')).style!.color, error);
  });

  testWidgets('says when the idea was read and when it is asked again', (t) async {
    FeedItem at({int? answered, DateTime? next}) {
      final c = check(answered: answered);
      return FeedItem(post: c.post, bookTitle: c.bookTitle, conceptName: c.conceptName, pages: c.pages, answered: answered,
          readAt: t0.subtract(const Duration(days: 3, hours: 2)), nextCheck: next);
    }

    await t.pumpWidget(app(FakeAppState(services, checks: [at()])));
    expect(find.text('You read this 3 days ago'), findsOneWidget);
    await t.pumpWidget(app(FakeAppState(services, checks: [at(answered: 1, next: t0.add(const Duration(days: 7)))])));
    expect(find.text('Right. Next check in 7 days.'), findsOneWidget);
    await t.pumpWidget(app(FakeAppState(services, checks: [at(answered: 0, next: t0.add(const Duration(days: 1)))])));
    expect(find.text('Not quite. I will ask again tomorrow.'), findsOneWidget);
  });

  test('days are said the way people say them', () {
    expect(daysAgo(t0.subtract(const Duration(hours: 5)), t0), 'today');
    expect(daysAgo(t0.subtract(const Duration(hours: 30)), t0), 'yesterday');
    expect(daysAgo(t0.subtract(const Duration(days: 9)), t0), '9 days ago');
    expect(inDays(t0.add(const Duration(days: 14, hours: -1)), t0), 'in 14 days');
  });

  testWidgets('quiz golden', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(FakeAppState(services, checks: [check(answered: 1)])));
    await expectLater(find.byType(FeedScreen), matchesGoldenFile('goldens/quiz.png'));
  });
}
