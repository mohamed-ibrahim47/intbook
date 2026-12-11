import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/main.dart';

import 'support/fake_app_state.dart';

void main() {
  late AppServices services;
  setUp(() async => services = await testServices());
  tearDown(() => services.repo.db.close());

  testWidgets('app starts on the feed and every tab opens', (t) async {
    await t.pumpWidget(IntBookApp(FakeAppState(services)));
    expect(find.text('IntBook'), findsOneWidget);
    for (final tab in ['Reels', 'Map', 'Library']) {
      await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)));
      await t.pumpAndSettle();
    }
    expect(find.text('Add book'), findsOneWidget);
  });

  testWidgets('dark by default, even on a light-mode phone (review M4)', (t) async {
    t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    await t.pumpWidget(IntBookApp(FakeAppState(services)));
    expect(Theme.of(t.element(find.text('IntBook'))).brightness, Brightness.dark);
  });
}
