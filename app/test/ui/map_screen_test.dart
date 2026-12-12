import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/concept_map.dart';
import 'package:intbook/core/map_model.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/map_screen.dart';
import 'package:intbook/ui/theme.dart';

import '../core/map_model_test.dart' show build, c, kafkaAndDdia;
import '../support/fake_app_state.dart';

BookRow row(String id, String title, {bool paused = false}) =>
    BookRow(id: id, title: title, status: 'ready', paused: paused, chapters: 10, mappedChapters: 10, concepts: 5, seen: 2);

void main() {
  late AppServices services;
  setUp(() async => services = await testServices());
  tearDown(() => services.repo.db.close());

  final books = [row('k', 'Kafka: The Definitive Guide'), row('d', 'Designing Data-Intensive Applications', paused: true)];
  MapModel model() => build(kafkaAndDdia(), seen: {'k:log', 'k:leader'}, passed: {'k:log'}, paused: {'d'});

  Widget app(AppState s) => AppScope(state: s, child: MaterialApp(theme: intbookTheme(Brightness.dark), home: const MapScreen()));

  testWidgets('graph first; the toggle shows the learning path with % and next', (t) async {
    await t.pumpWidget(app(FakeAppState(services, books: books, map: model())));
    expect(find.text('isr'), findsOneWidget);
    expect(find.descendant(of: find.byType(InteractiveViewer), matching: find.byIcon(Icons.bookmark)), findsOneWidget); // the next concept
    expect(find.text('2 books'), findsNWidgets(2)); // k:leader and d:replication are linked
    await t.tap(find.text('Path'));
    await t.pumpAndSettle();
    expect(find.text('6. Kafka internals'), findsOneWidget);
    expect(find.text('67%'), findsOneWidget);
    expect(find.text('isr · next'), findsOneWidget);
  });

  testWidgets('the graph opens with the next concept on screen', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(FakeAppState(services, books: books, map: model())));
    await t.pump();
    final r = t.getRect(find.text('isr'));
    expect(r.left, greaterThanOrEqualTo(0));
    expect(r.right, lessThanOrEqualTo(360));
  });

  testWidgets('book chips filter, and a paused book says so', (t) async {
    final s = FakeAppState(services, books: books, map: model());
    await t.pumpWidget(app(s));
    expect(find.textContaining('paused'), findsOneWidget);
    await t.tap(find.textContaining('Designing Data'));
    await t.pump();
    expect(s.calls, contains('map-book d'));
    await t.tap(find.text('All'));
    await t.pump();
    expect(s.calls, contains('map-book null'));
  });

  testWidgets('200 concepts render without errors', (t) async {
    final concepts = {for (var i = 0; i < 200; i++) 'b:n$i': c('b', 'node number $i', i)};
    final big = MapModel.build(
        map: ConceptMap(concepts: concepts, prereqs: {for (var i = 1; i < 200; i += 2) 'b:n$i': {'b:n${i - 1}'}}),
        seen: const {},
        passed: const {},
        chapterOf: const {},
        chapterTitles: const {});
    await t.pumpWidget(app(FakeAppState(services, books: [row('b', 'Big')], map: big)));
    expect(t.takeException(), isNull);
    await t.tap(find.text('Path'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('no map yet', (t) async {
    await t.pumpWidget(app(FakeAppState(services)));
    expect(find.text('No map yet'), findsOneWidget);
  });

  for (final view in ['Graph', 'Path']) {
    testWidgets('map golden ($view)', (t) async {
      t.view.physicalSize = const Size(1080, 2340);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(app(FakeAppState(services, books: books, map: model())));
      if (view == 'Path') {
        await t.tap(find.text('Path'));
        await t.pumpAndSettle();
      }
      await expectLater(find.byType(MapScreen), matchesGoldenFile('goldens/map_${view.toLowerCase()}.png'));
    });
  }
}
