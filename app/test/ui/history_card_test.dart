import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/library_screen.dart';
import 'package:intbook/ui/post_card.dart';
import 'package:intbook/ui/theme.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../support/fake_app_state.dart';

FeedItem history({bool web = true, NewerNote? newer}) => FeedItem(
      post: Post(
        id: 'k:isr#history',
        conceptId: 'k:isr',
        bookId: 'k',
        kind: PostKind.history,
        language: 'en',
        source: web ? SourceLabel.web : SourceLabel.general,
        citations: const [],
        title: 'Why Kafka keeps an in-sync replica set',
        body: 'Early Kafka releases copied writes to every replica. Waiting for all of them made one slow broker stall '
            'producers, so the **ISR** was added: only replicas that keep up count for a commit.',
        links: web
            ? const [
                WebSource(title: 'KIP: replication design', url: 'https://example.org/kip'),
                WebSource(title: 'Kafka docs: replication', url: 'https://example.org/docs'),
              ]
            : const [],
        newer: newer,
        createdAt: DateTime.utc(2026, 12, 12),
      ),
      bookTitle: 'Kafka: The Definitive Guide',
      conceptName: 'In-sync replicas',
      pages: '',
    );

void main() {
  late AppServices services;
  setUp(() async {
    services = await testServices();
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });
  tearDown(() => services.repo.db.close());

  Widget app(AppState s, Widget child) => AppScope(state: s, child: MaterialApp(theme: intbookTheme(Brightness.dark), home: Scaffold(body: child)));

  testWidgets('a web history card: not signed by the book, 🌐 links that open', (t) async {
    final opened = <Uri>[];
    openLink = (u) async {
      opened.add(u);
      return true;
    };
    addTearDown(() => openLink = defaultOpenLink);
    await t.pumpWidget(app(FakeAppState(services), SingleChildScrollView(child: PostCard(history()))));
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Kafka: The Definitive Guide'), findsNothing);
    expect(find.textContaining('🌐 web'), findsOneWidget);
    expect(find.textContaining('📖'), findsNothing);
    await t.tap(find.text('KIP: replication design'));
    expect(opened, [Uri.parse('https://example.org/kip')]);
  });

  testWidgets('without sources it says general knowledge', (t) async {
    await t.pumpWidget(app(FakeAppState(services), SingleChildScrollView(child: PostCard(history(web: false)))));
    expect(find.textContaining('💭 general knowledge'), findsOneWidget);
  });

  testWidgets('a newer-sources note is shown apart from the history', (t) async {
    await t.pumpWidget(app(
        FakeAppState(services),
        SingleChildScrollView(
            child: PostCard(history(newer: const NewerNote(text: 'Newer releases default to KRaft, not ZooKeeper.', url: 'https://example.org/kraft'))))));
    expect(find.textContaining('Newer sources say'), findsOneWidget);
    expect(find.textContaining('KRaft'), findsOneWidget);
  });

  testWidgets('Library has a History mode switch', (t) async {
    final s = FakeAppState(services);
    await t.pumpWidget(AppScope(state: s, child: MaterialApp(theme: intbookTheme(Brightness.dark), home: const LibraryScreen())));
    await t.tap(find.text('History mode'));
    await t.pump();
    expect(s.calls, contains('history true'));
  });

  testWidgets('history card golden', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(
        FakeAppState(services),
        SingleChildScrollView(
            child: PostCard(history(newer: const NewerNote(text: 'Newer releases default to KRaft, not ZooKeeper.', url: 'https://example.org/kraft'))))));
    await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/history.png'));
    await t.pumpWidget(const SizedBox());
  });
}
