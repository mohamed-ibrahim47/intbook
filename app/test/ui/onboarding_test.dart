import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/main.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/onboarding.dart';
import 'package:intbook/ui/theme.dart';

import '../support/fake_app_state.dart';

void main() {
  late AppServices services;
  setUp(() async => services = await testServices());
  tearDown(() => services.repo.db.close());

  Widget app(AppState s, {Future<String?> Function()? pick}) =>
      AppScope(state: s, child: MaterialApp(theme: intbookTheme(Brightness.dark), home: Onboarding(pickFile: pick)));

  Future<void> next(WidgetTester t, String button) async {
    await t.tap(find.text(button));
    await t.pumpAndSettle();
  }

  testWidgets('welcome → choice → key → first book → language and history → start reading', (t) async {
    final s = FakeAppState(services, provider: false, onboarded: false);
    await t.pumpWidget(app(s, pick: () async => r'D:\books\kafka.pdf'));
    expect(find.text('Start'), findsOneWidget);
    await next(t, 'Start');
    expect(find.text('How should IntBook write?'), findsOneWidget);
    expect(find.text('Gemini (free)'), findsOneWidget);
    expect(find.text('Coming in a later version'), findsOneWidget); // Claude API key (M10)
    expect(find.text('Needs setup at release'), findsOneWidget); // My Claude Code without a GitHub client id
    await next(t, 'Next');
    expect(find.text('Get my free key'), findsOneWidget);
    await next(t, 'Later');
    expect(find.text('Add your first book'), findsOneWidget);
    await next(t, 'Add book');
    expect(s.calls, contains(r'add D:\books\kafka.pdf'));
    await next(t, 'Next');
    expect(find.text('Language of new posts'), findsOneWidget);
    await t.tap(find.text('Arabic'));
    await t.pump();
    expect(s.calls, contains('language ar'));
    await t.tap(find.text('History mode'));
    await t.pump();
    expect(s.calls, contains('history true'));
    await next(t, 'Start reading');
    expect(s.calls, contains('onboarded'));
  });

  testWidgets('saving a key shows the privacy notice before the next step (M8 review C-1)', (t) async {
    final s = FakeAppState(services, provider: false, onboarded: false);
    await t.pumpWidget(app(s));
    await next(t, 'Start');
    await next(t, 'Next');
    await t.enterText(find.byType(TextField), 'AIzaTYPED');
    await next(t, 'Check and save');
    expect(s.calls, contains('key gemini AIzaTYPED'));
    expect(find.textContaining("On Google's free tier"), findsOneWidget);
    expect(find.text('Add your first book'), findsNothing);
    await next(t, 'OK, continue');
    expect(find.text('Add your first book'), findsOneWidget);
  });

  testWidgets('skipping the key and the book still reaches the end', (t) async {
    final s = FakeAppState(services, provider: false, onboarded: false);
    await t.pumpWidget(app(s));
    await next(t, 'Start');
    await next(t, 'Next');
    await next(t, 'Later');
    await next(t, 'Later');
    await next(t, 'Start reading');
    expect(s.calls, contains('onboarded'));
  });

  testWidgets('back after closing half-way: a saved key shows as saved', (t) async {
    final s = FakeAppState(services, provider: true, onboarded: false);
    await t.pumpWidget(app(s));
    await next(t, 'Start');
    await next(t, 'Next');
    expect(find.text('Key saved'), findsOneWidget);
    expect(find.text('Get my free key'), findsNothing);
  });

  testWidgets('the app opens on onboarding until it is finished, then on the tabs', (t) async {
    final s = FakeAppState(services, onboarded: false);
    await t.pumpWidget(IntBookApp(s));
    expect(find.byType(Onboarding), findsOneWidget);
    await s.finishOnboarding();
    await t.pumpAndSettle();
    expect(find.byType(Onboarding), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  for (final step in [0, 1, 2]) {
    testWidgets('onboarding golden step $step', (t) async {
      t.view.physicalSize = const Size(1080, 2340);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(app(FakeAppState(services, provider: false, onboarded: false)));
      for (final b in ['Start', 'Next'].take(step)) {
        await next(t, b);
      }
      await expectLater(find.byType(Onboarding), matchesGoldenFile('goldens/onboarding_$step.png'));
    });
  }
}
