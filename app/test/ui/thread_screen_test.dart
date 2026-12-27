import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/engine/asker.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/feed_screen.dart';
import 'package:intbook/ui/theme.dart';
import 'package:intbook/ui/thread_screen.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../support/fake_app_state.dart';
import 'feed_screen_test.dart' show row, t0;
import 'reels_screen_test.dart' show reel;
import 'social_feed_test.dart' show flow, fpost, pitfall;

Post answer(String question, {String body = 'Only a follower in the ISR can take over, so a record that all of them have is safe.'}) => Post(
      id: 'k:leader#answer#$question',
      conceptId: 'k:leader',
      bookId: 'k',
      kind: PostKind.answer,
      language: 'en',
      source: SourceLabel.book,
      citations: const [Citation(bookId: 'k', unit: 3, quote: 'only in-sync replicas are eligible to be elected as partition leaders')],
      title: question,
      body: body,
      createdAt: t0,
    );

/// Holds the answer back, so the waiting row can be looked at.
class _Slow extends FakeAppState {
  _Slow(super.services, {super.books});
  final gate = Completer<void>();
  @override
  Future<AskResult> ask(String conceptId, String question) async {
    await gate.future;
    return super.ask(conceptId, question);
  }
}

/// Marks thread posts read, as the app does.
class _Reads extends FakeAppState {
  _Reads(super.services, {super.books});
  @override
  Future<void> markSeen(String postId) async {
    for (final e in threads.entries.toList()) {
      threads[e.key] = [for (final f in e.value) f.post.id == postId ? f.copyWith(seen: true) : f];
    }
    await super.markSeen(postId);
  }
}

void main() {
  late AppServices services;
  setUp(() async {
    services = await testServices(now: () => t0);
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });
  tearDown(() => services.repo.db.close());

  Widget app(AppState s, {Widget home = const ThreadScreen('k:leader'), double scale = 1}) => AppScope(
      state: s,
      child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: intbookTheme(Brightness.dark),
          builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
          home: home));
  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
  }

  /// Leaves the screen and lets the double-tap timer run out.
  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(milliseconds: 400));
  }

  List<FeedItem> thread() => [
        fpost('a', body: 'Every partition has one leader. If it dies, an in-sync follower takes over.', others: 3),
        fpost('b', angle: 'example', title: 'Make the leader wait', body: 'Ask it to wait for its in-sync followers:\n```\nprops.put("acks", "all");\n```', pages: 'p. 118'),
        pitfall,
        fpost('q', angle: 'recall', title: 'Who can lead?', body: 'Three replicas, one far behind. Which can become leader?\n\nThe two in the ISR.', pages: 'p. 114'),
      ];
  FakeAppState state() => FakeAppState(services, books: [row('ready')])..threads['k:leader'] = thread();

  testWidgets('the thread shows whole posts in order, with their labels', (t) async {
    phone(t);
    await t.pumpWidget(app(state()));
    await t.pumpAndSettle();
    expect(find.text('Kafka: The Definitive Guide'), findsOneWidget); // once, on the first post
    expect(find.text('Example'), findsOneWidget);
    expect(find.text('Watch out'), findsOneWidget);
    expect(find.textContaining('… more', findRichText: true), findsNothing);
    expect(find.text('Show the answer'), findsOneWidget);
    await end(t);
  });

  testWidgets('a question: waiting, then the answer with its quote', (t) async {
    phone(t);
    final s = _Slow(services, books: [row('ready')])..threads['k:leader'] = thread();
    s.onAsk = (q) => AskResult(answer: answer(q));
    await t.pumpWidget(app(s));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '  Who can take over?  ');
    await t.tap(find.byTooltip('Send'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Looking through the pages…'), findsOneWidget);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    s.gate.complete();
    await t.pumpAndSettle();
    expect(s.calls, contains('ask k:leader Who can take over?'));
    expect(find.text('You asked'), findsOneWidget);
    expect(find.textContaining('only in-sync replicas are eligible'), findsOneWidget);
    expect(find.text('Looking through the pages…'), findsNothing);
    await end(t);
  });

  testWidgets('no answer: the reason, and the question ready to be asked again', (t) async {
    phone(t);
    final s = state()..onAsk = (_) => const AskResult(message: notInPages);
    await t.pumpWidget(app(s));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Best pizza?');
    await t.testTextInput.receiveAction(TextInputAction.send);
    await t.pumpAndSettle();
    expect(find.text(notInPages), findsOneWidget);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, 'Best pizza?');
    await end(t);
  });

  testWidgets('an answer can be removed from the ⋯ menu', (t) async {
    phone(t);
    final s = state()..threads['k:leader'] = [thread().first, FeedItem(post: answer('Why?'), bookTitle: 'K', conceptName: 'L', pages: 'p. 1', seen: true)];
    await t.pumpWidget(app(s));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('More options').last);
    await t.pumpAndSettle();
    expect(find.text('This is wrong'), findsNothing);
    await t.tap(find.text('Remove'));
    await t.pumpAndSettle();
    expect(find.text('You asked'), findsNothing);
    await end(t);
  });

  testWidgets('no question box when the app cannot ask', (t) async {
    await t.pumpWidget(app(state()..hasProvider = false));
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await end(t);
  });

  testWidgets('from the feed: the thread link opens it, Ask opens it with the cursor in the box', (t) async {
    phone(t);
    final s = state()..feed = [thread().first];
    await t.pumpWidget(app(s, home: const FeedScreen()));
    await t.tap(find.text('3 more in this thread'));
    await t.pumpAndSettle();
    expect(find.byType(ThreadScreen), findsOneWidget);
    expect(t.testTextInput.isVisible, isFalse);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Ask'));
    await t.pumpAndSettle();
    expect(t.testTextInput.isVisible, isTrue);
    await end(t);
  });

  testWidgets('a post read in the thread counts as read', (t) async {
    phone(t);
    final s = state();
    await t.pumpWidget(app(s));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 4));
    expect(s.calls, contains('seen a'));
    await end(t);
  });

  testWidgets('a carousel stays on its slide when the post becomes read', (t) async {
    phone(t);
    final c = fpost('c', slides: const [Slide(caption: 'First slide'), Slide(caption: 'Second slide')]);
    final s = _Reads(services, books: [row('ready')])..threads['k:leader'] = [c];
    await t.pumpWidget(app(s));
    await t.pumpAndSettle();
    await t.fling(find.text('First slide'), const Offset(-300, 0), 1000);
    await t.pumpAndSettle();
    expect(find.text('Second slide').hitTestable(), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(s.threads['k:leader']!.single.seen, isTrue);
    expect(find.text('Second slide').hitTestable(), findsOneWidget);
    await end(t);
  });

  testWidgets('nothing overflows at 2x text, with a carousel, a diagram, a reel and an Arabic post', (t) async {
    phone(t);
    final s = state()
      ..threads['k:leader'] = [
        fpost('ar', language: 'ar', title: 'القائد', body: 'يستقبل كل عمليات الكتابة.\n```\nsend();\n```'),
        fpost('d', diagram: flow),
        fpost('c', slides: const [Slide(caption: 'One', diagram: flow), Slide(caption: 'Two')]),
        reel(1),
        FeedItem(post: answer('Why?'), bookTitle: 'Kafka: The Definitive Guide', conceptName: 'L', pages: 'p. 1', seen: true),
      ];
    await t.pumpWidget(app(s, scale: 2));
    await t.pumpAndSettle();
    for (var i = 0; i < 8; i++) {
      await t.drag(find.byType(SingleChildScrollView).first, const Offset(0, -500));
      await t.pump();
      expect(t.takeException(), isNull);
    }
    await end(t);
  });

  testWidgets('thread goldens', (t) async {
    phone(t);
    final s = state();
    s.threads['k:leader'] = [
      ...thread(),
      reel(1),
      FeedItem(post: answer('Can I lose a record if two brokers die?'), bookTitle: 'Kafka: The Definitive Guide', conceptName: 'Leader replica', pages: 'p. 114', seen: true)
    ];
    await t.pumpWidget(app(s));
    await t.pumpAndSettle();
    await expectLater(find.byType(ThreadScreen), matchesGoldenFile('goldens/thread.png'));
    await t.drag(find.byType(SingleChildScrollView).first, const Offset(0, -2000));
    await t.pumpAndSettle();
    await expectLater(find.byType(ThreadScreen), matchesGoldenFile('goldens/thread_end.png'));
    await end(t);
  });
}
