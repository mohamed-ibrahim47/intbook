import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/library_screen.dart';
import 'package:intbook/ui/theme.dart';

import '../support/fake_app_state.dart';

BookRow row(String id, String title, String status, {bool paused = false, int mapped = 16, int seen = 12}) =>
    BookRow(id: id, title: title, status: status, paused: paused, chapters: 16, mappedChapters: mapped, concepts: 40, seen: seen);

void main() {
  late AppServices services;
  setUp(() async => services = await testServices());
  tearDown(() => services.repo.db.close());

  Widget app(AppState s, {Future<String?> Function()? pick}) =>
      AppScope(state: s, child: MaterialApp(theme: intbookTheme(Brightness.dark), home: LibraryScreen(pickFile: pick)));

  final books = [
    row('k', 'Kafka: The Definitive Guide', 'ready'),
    row('d', 'Designing Data-Intensive Applications', 'mapping', mapped: 3, seen: 0),
    row('x', 'Database Internals', 'ready', paused: true, seen: 0),
  ];

  testWidgets('books show their map status or progress, and the quota line', (t) async {
    await t.pumpWidget(app(FakeAppState(services, books: books)));
    expect(find.text('12 of 40 concepts seen'), findsOneWidget);
    expect(find.text('Map 3 / 16 chapters'), findsOneWidget);
    expect(find.textContaining('Paused'), findsOneWidget);
    expect(find.text('Today 14 / 520 free requests'), findsOneWidget);
  });

  testWidgets('the switch pauses and resumes a book', (t) async {
    final s = FakeAppState(services, books: books);
    await t.pumpWidget(app(s));
    await t.tap(find.byType(Switch).at(1)); // 0 is History mode
    await t.pump();
    expect(s.calls, contains('pause k true'));
  });

  testWidgets('Add book picks a file and imports it', (t) async {
    final s = _AddState(services);
    await t.pumpWidget(app(s, pick: () async => r'D:\books\new.pdf'));
    await t.tap(find.text('Add book'));
    await t.pumpAndSettle();
    expect(s.added, [r'D:\books\new.pdf']);
    expect(find.text('Added. Building its map…'), findsOneWidget);
  });

  testWidgets('an import error is shown', (t) async {
    final s = _AddState(services, error: 'This book is already in your library.');
    await t.pumpWidget(app(s, pick: () async => 'x.pdf'));
    await t.tap(find.text('Add book'));
    await t.pumpAndSettle();
    expect(find.text('This book is already in your library.'), findsOneWidget);
  });

  testWidgets('library golden', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(FakeAppState(services, books: books)));
    await expectLater(find.byType(LibraryScreen), matchesGoldenFile('goldens/library.png'));
  });
}

class _AddState extends FakeAppState {
  _AddState(super.services, {this.error});
  final String? error;
  final added = <String>[];

  @override
  Future<String?> addBook(String path) async {
    added.add(path);
    return error;
  }
}
