import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/map_model.dart' show ConceptState;
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/core/topics.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/feed_screen.dart';
import 'package:intbook/ui/post_card.dart';
import 'package:intbook/ui/post_style.dart';
import 'package:intbook/ui/reels_screen.dart';
import 'package:intbook/ui/share_post.dart';
import 'package:intbook/ui/theme.dart';
import 'package:intbook/ui/topic_screen.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../support/fake_app_state.dart';
import 'feed_screen_test.dart' show row, t0;
import 'quiz_card_test.dart' show check;
import 'reels_screen_test.dart' show reel;

const flow = Diagram(nodes: [
  DiagramNode(id: 'p', label: 'Producer'),
  DiagramNode(id: 'l', label: 'Leader'),
  DiagramNode(id: 'f1', label: 'Follower'),
  DiagramNode(id: 'f2', label: 'Follower'),
], edges: [
  DiagramEdge(from: 'p', to: 'l'),
  DiagramEdge(from: 'l', to: 'f1'),
  DiagramEdge(from: 'l', to: 'f2'),
], highlight: {'l'});

const longBody = 'Every partition has one leader. Producers send every write to it, and the followers copy its log in the same order. '
    'If the leader dies, one of the followers that has kept up takes its place, so a committed record is still there.\n\n'
    '- `acks=all` waits for the in-sync replicas\n- `acks=1` does not';

FeedItem fpost(String id,
        {String title = 'What happens to your writes when a broker dies?',
        String body = longBody,
        String? angle,
        Diagram? diagram,
        List<Slide> slides = const [],
        String language = 'en',
        String concept = 'k:leader',
        String name = 'Leader replica',
        String pages = 'p. 112',
        int others = 0}) =>
    FeedItem(
      post: Post(
          id: id,
          conceptId: concept,
          bookId: 'k',
          kind: slides.isEmpty ? PostKind.text : PostKind.carousel,
          language: language,
          source: SourceLabel.book,
          citations: const [Citation(bookId: 'k', unit: 3, quote: 'q')],
          title: title,
          body: body,
          angle: angle,
          diagram: diagram,
          slides: slides,
          createdAt: t0),
      bookTitle: 'Kafka: The Definitive Guide',
      conceptName: name,
      pages: pages,
      others: others,
    );

final pitfall = fpost('w',
    title: 'With acks=1, “saved” can still mean lost.',
    body: 'The leader answers before any follower has a copy. If it dies in that moment, the record is gone, and the producer was told it was safe.',
    angle: 'pitfall',
    concept: 'k:acks',
    name: 'Producer acks',
    pages: 'p. 118');

Topic topic(String title, int done, int total) => Topic(key: 'k#$title', bookId: 'k', title: title, ideas: [
      for (var i = 0; i < total; i++)
        TopicIdea(id: i == 0 && title == 'Replication' ? 'k:leader' : 'k:$title$i', name: i == 6 ? 'Unclean leader election' : 'Idea ${i + 1}', state: i < done ? ConceptState.seen : ConceptState.notSeen)
    ]);

void main() {
  late AppServices services;
  setUp(() async {
    services = await testServices(now: () => t0);
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });
  tearDown(() => services.repo.db.close());

  Widget app(AppState s, {Widget home = const FeedScreen(), double scale = 1, Brightness brightness = Brightness.dark}) => AppScope(
      state: s,
      child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: intbookTheme(brightness),
          builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
          home: home));
  void phone(WidgetTester t, {double width = 1080}) {
    t.view.physicalSize = Size(width, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
  }

  /// Leaves the screen and lets the double-tap timer run out.
  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(milliseconds: 400));
  }

  FakeAppState mixed() => FakeAppState(services, books: [row('ready')], feed: [
        fpost('a', diagram: flow, others: 3),
        fpost('b', title: 'Three settings decide if a record can be lost', angle: 'compare', name: 'Producer acks', concept: 'k:acks'),
        pitfall,
        fpost('c', title: 'Follow one write', body: 'Four steps from producer to safe.', slides: const [
          Slide(caption: 'A producer sends the record to the leader.', diagram: flow),
          Slide(caption: 'Followers fetch it.'),
        ]),
        for (var i = 0; i < 6; i++) fpost('d$i', title: 'Lesson $i', angle: 'example'),
      ], checks: [
        check()
      ], reels: [
        reel(1),
        reel(2)
      ])
        ..topics = [topic('Replication', 6, 14), topic('Producers', 7, 10), topic('Storage', 0, 8)];

  group('text', () {
    testWidgets('long text is cut with "more", which opens it in place and stays open', (t) async {
      phone(t);
      await t.pumpWidget(app(FakeAppState(services, feed: [fpost('a')])));
      expect(find.textContaining('… more', findRichText: true), findsOneWidget);
      expect(find.textContaining('does not', findRichText: true), findsNothing);
      await t.tap(find.textContaining('… more', findRichText: true));
      await t.pumpAndSettle();
      expect(find.textContaining('… more', findRichText: true), findsNothing);
      expect(find.textContaining('does not', findRichText: true), findsOneWidget);
      await end(t);
    });

    testWidgets('short text is whole, without "more"', (t) async {
      await t.pumpWidget(app(FakeAppState(services, feed: [fpost('a', body: 'One replica is the **leader**.')])));
      expect(find.textContaining('One replica is the leader.', findRichText: true), findsOneWidget);
      expect(find.textContaining('more', findRichText: true), findsNothing);
      await end(t);
    });

    testWidgets('a second paragraph or code after the text is never hidden without a sign', (t) async {
      await t.pumpWidget(app(FakeAppState(services, feed: [fpost('a', body: 'Short.\n\nAlso short.\n```\ncode();\n```\nAfter the code.')])));
      expect(find.textContaining('… more', findRichText: true), findsOneWidget);
      expect(find.textContaining('code();'), findsOneWidget);
      await end(t);
    });

    testWidgets('Think first hides the answer until asked', (t) async {
      final p = fpost('q', angle: 'recall', title: 'Who can lead?', body: 'Three replicas, one is behind. Which can lead?\n\nOnly the two that kept up.');
      await t.pumpWidget(app(FakeAppState(services, feed: [p])));
      expect(find.text('Think first'), findsOneWidget);
      expect(find.textContaining('Only the two', findRichText: true), findsNothing);
      await t.tap(find.text('Show the answer'));
      await t.pumpAndSettle();
      expect(find.textContaining('Only the two', findRichText: true), findsOneWidget);
      await end(t);
    });
  });

  group('looks', () {
    test('each kind of post gets its own', () {
      expect(lookOf(pitfall.post), PostLook.statement);
      expect(lookOf(fpost('x', diagram: flow).post), PostLook.text);
      expect(lookOf(fpost('x', slides: const [Slide(caption: 'a'), Slide(caption: 'b')]).post), PostLook.slides);
      expect(lookOf(fpost('x', angle: 'recall', body: 'Why?\n\nBecause.').post), PostLook.question);
      expect(lookOf(fpost('x', angle: 'recall', body: 'No question here.\n\nMore.').post), PostLook.text);
      expect(lookOf(fpost('x', angle: 'pitfall', title: 'long ' * 40).post), PostLook.text);
      final lessons = {for (var i = 0; i < 40; i++) lookOf(fpost('lesson$i').post)};
      expect(lessons, {PostLook.text, PostLook.statement});
    });

    test('white text is readable on every card colour', () {
      for (final c in cardColours) {
        final contrast = 1.05 / (c.computeLuminance() + 0.05);
        expect(contrast, greaterThan(7), reason: '$c');
      }
    });

    test('initials', () {
      expect(bookInitials('Kafka: The Definitive Guide'), 'Ka');
      expect(bookInitials('Designing Data-Intensive Applications'), 'DD');
      expect(bookInitials('The Go Programming Language'), 'GP');
      expect(bookInitials('كتاب الشبكات'), 'كا');
      expect(bookInitials('— ? —'), 'B');
      expect(bookInitials(''), 'B');
    });
  });

  testWidgets('double tap on the picture means Got it, once', (t) async {
    final s = FakeAppState(services, feed: [pitfall]);
    await t.pumpWidget(app(s));
    expect(find.text('Double-tap = Got it'), findsOneWidget);
    for (var i = 0; i < 2; i++) {
      await t.tap(find.text('With acks=1, “saved” can still mean lost.'));
      await t.pump(const Duration(milliseconds: 80));
      await t.tap(find.text('With acks=1, “saved” can still mean lost.'));
      await t.pumpAndSettle();
    }
    expect(s.calls.where((c) => c == 'got w true'), hasLength(1));
    expect(s.calls, isNot(contains('got w false')));
    await end(t);
  });

  testWidgets('Share sends the text with the book and page', (t) async {
    final sent = <String>[];
    shareText = (x) async => sent.add(x);
    addTearDown(() => shareText = defaultShareText);
    await t.pumpWidget(app(FakeAppState(services, feed: [fpost('a', body: 'One **leader**.\n```\nsend();\n```')])));
    await t.tap(find.byTooltip('Share'));
    expect(sent.single, 'What happens to your writes when a broker dies?\n\nOne leader.\n\nsend();\n\n— Kafka: The Definitive Guide, p. 112');
    await end(t);
  });

  testWidgets('Ask is there only when the app can ask', (t) async {
    await t.pumpWidget(app(FakeAppState(services, feed: [fpost('a')], provider: false)));
    expect(find.text('Ask'), findsNothing);
    await t.pumpWidget(app(FakeAppState(services, feed: [fpost('a')])..claudeCode = true));
    expect(find.text('Ask'), findsNothing);
    await t.pumpWidget(app(FakeAppState(services, feed: [fpost('a')])));
    expect(find.text('Ask'), findsOneWidget);
    await end(t);
  });

  group('read', () {
    testWidgets('a post does not count as read while another screen covers it', (t) async {
      phone(t);
      final s = FakeAppState(services, feed: [fpost('a')]);
      await t.pumpWidget(app(s));
      await t.pump(const Duration(seconds: 1));
      final nav = t.state<NavigatorState>(find.byType(Navigator).first)..push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 5));
      expect(s.calls, isNot(contains('seen a')));
      nav.pop();
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 4));
      expect(s.calls, contains('seen a'));
      await end(t);
    });

    testWidgets('a post taller than the screen still counts as read', (t) async {
      phone(t);
      var seen = 0;
      await t.pumpWidget(MaterialApp(
          home: SingleChildScrollView(child: SeenTracker(id: 'tall', onSeen: () => seen++, child: const SizedBox(height: 3000, width: 300)))));
      await t.pump(const Duration(seconds: 4));
      expect(seen, 1);
      await end(t);
    });
  });

  group('mixed feed', () {
    testWidgets('a reel in the feed opens the player on it and closes back to the feed', (t) async {
      phone(t);
      final s = FakeAppState(services, feed: [fpost('a', body: 'Short.')], reels: [reel(1), reel(2)]);
      await t.pumpWidget(app(s));
      await t.tap(find.byIcon(Icons.play_arrow_rounded).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(ReelsScreen), findsOneWidget);
      expect(find.text('Followers copy the leader.'), findsOneWidget);
      await t.tap(find.byTooltip('Close'));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(ReelsScreen), findsNothing);
      await end(t);
    });

    testWidgets('new things arriving while reading do not move the post on screen', (t) async {
      phone(t);
      final s = mixed()
        ..checks = const []
        ..reels = const [];
      await t.pumpWidget(app(s));
      await t.drag(find.byType(Scrollable).first, const Offset(0, -900));
      await t.pump();
      final card = find.byType(PostCard).hitTestable().first;
      final id = t.widget<PostCard>(card).item.post.id;
      Rect where() => t.getRect(find.byWidgetPredicate((w) => w is PostCard && w.item.post.id == id));
      final before = where();
      s
        ..checks = [check()]
        ..reels = [reel(1), reel(2)]
        ..feed = [...s.feed, fpost('late')]
        ..topics = [...s.topics, topic('New', 1, 3)];
      s.notifyListeners();
      await t.pump();
      expect(where(), before);
      await end(t);
    });

    testWidgets('circles: checks to review first, then topics; one opens its topic', (t) async {
      phone(t);
      await t.pumpWidget(app(mixed()));
      expect(find.text('Review'), findsOneWidget);
      expect(find.text('43%'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
      await t.tap(find.text('Replication'));
      await t.pumpAndSettle();
      expect(find.byType(TopicScreen), findsOneWidget);
      expect(find.text('6 of 14 ideas read'), findsOneWidget);
      expect(find.text('Next · Not written yet'), findsOneWidget);
      await end(t);
    });

    testWidgets('Review opens the waiting checks', (t) async {
      phone(t);
      final s = mixed();
      await t.pumpWidget(app(s));
      await t.tap(find.text('Review'));
      await t.pumpAndSettle();
      await t.tap(find.text('When it lags too long').hitTestable());
      await t.pump();
      expect(s.calls, contains('answer q1 1'));
      await end(t);
    });

    testWidgets('a progress strip says where the topic stands', (t) async {
      phone(t);
      await t.pumpWidget(app(mixed()));
      await t.scrollUntilVisible(find.text('Replication: 6 of 14 ideas'), 400, scrollable: find.byType(Scrollable).first);
      expect(find.text('Next: Unclean leader election'), findsOneWidget);
      await end(t);
    });
  });

  for (final (name, scale, width) in [('1.5x text', 1.5, 1080.0), ('2x text on a small phone', 2.0, 960.0)]) {
    testWidgets('nothing overflows with $name', (t) async {
      phone(t, width: width);
      await t.pumpWidget(app(mixed(), scale: scale));
      for (var i = 0; i < 12; i++) {
        await t.drag(find.byType(Scrollable).first, const Offset(0, -500));
        await t.pump();
        expect(t.takeException(), isNull);
      }
      await end(t);
    });
  }

  testWidgets('an Arabic post mirrors: picture on the right, text cut on the left', (t) async {
    phone(t);
    final ar = fpost('ar',
        language: 'ar',
        title: 'ماذا يحدث للكتابة عندما يتوقف broker؟',
        body: 'لكل partition قائد واحد يستقبل كل عمليات الكتابة، والمتابعون ينسخون السجل بالترتيب نفسه. إذا توقف القائد، يأخذ مكانه أحد المتابعين '
            'الموجودين في ISR، فتبقى السجلات المؤكدة موجودة. الإعداد `acks=all` ينتظر هؤلاء المتابعين قبل أن يخبر المنتج أن الكتابة آمنة.');
    await t.pumpWidget(app(FakeAppState(services, feed: [ar], books: [row('ready')])));
    expect(t.getCenter(find.text('Ka')).dx, greaterThan(300));
    expect(t.getCenter(find.byTooltip('More options')).dx, lessThan(60));
    expect(find.textContaining('… more', findRichText: true), findsOneWidget);
    await expectLater(find.byType(FeedScreen), matchesGoldenFile('goldens/feed_arabic.png'));
    await end(t);
  });

  for (final b in Brightness.values) {
    testWidgets('mixed feed goldens (${b.name})', (t) async {
      phone(t);
      await t.pumpWidget(app(mixed(), brightness: b));
      await expectLater(find.byType(FeedScreen), matchesGoldenFile('goldens/feed_mixed_${b.name}.png'));
      for (var i = 2; i <= (b == Brightness.dark ? 4 : 2); i++) {
        await t.drag(find.byType(Scrollable).first, const Offset(0, -640));
        await t.pump();
        await expectLater(find.byType(FeedScreen), matchesGoldenFile('goldens/feed_mixed_${b.name}_$i.png'));
      }
      await end(t);
    });
  }

  testWidgets('topic golden', (t) async {
    phone(t);
    final s = mixed()..threadSizes = {'k:leader': 4};
    await t.pumpWidget(app(s, home: const TopicScreen('k#Replication')));
    await expectLater(find.byType(TopicScreen), matchesGoldenFile('goldens/topic.png'));
    await end(t);
  });
}
