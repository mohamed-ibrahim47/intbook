import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/key_setup.dart';
import 'package:intbook/ui/onboarding.dart';
import 'package:intbook/ui/post_card.dart';
import 'package:intbook/ui/settings_screen.dart';
import 'package:intbook/ui/theme.dart';

import '../support/fake_app_state.dart';

void main() {
  late AppServices services;
  setUp(() async => services = await testServices());
  tearDown(() => services.repo.db.close());

  Widget app(AppState s, Widget home) => AppScope(state: s, child: MaterialApp(theme: intbookTheme(Brightness.dark), home: home));
  Widget setup(AppState s, {VoidCallback? onSaved}) =>
      app(s, Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(16), child: KeySetup(provider: 'claude', onSaved: onSaved))));
  bool enabled(WidgetTester t, String label) => t.widget<FilledButton>(find.widgetWithText(FilledButton, label)).onPressed != null;

  testWidgets('Claude key: Console link, billing line, three models with a price, none picked, save waits for a model', (t) async {
    final opened = <Uri>[];
    openLink = (u) async {
      opened.add(u);
      return true;
    };
    addTearDown(() => openLink = defaultOpenLink);
    final s = FakeAppState(services, provider: false);
    var saved = false;
    await t.pumpWidget(setup(s, onSaved: () => saved = true));
    expect(find.text(claudeBillingLine), findsOneWidget);
    await t.tap(find.text('Get a key'));
    expect(opened, [Uri.parse(claudeKeyUrl)]);
    for (final m in ['Haiku 5.5', 'Sonnet 5.5', 'Opus 5.5']) {
      expect(find.text(m), findsOneWidget);
    }
    expect(find.textContaining('per 300-page book'), findsNWidgets(3));
    expect(find.byIcon(Icons.radio_button_checked), findsNothing);
    expect(enabled(t, 'Check and save'), isFalse);
    await t.tap(find.text('Sonnet 5.5'));
    await t.pump();
    expect(enabled(t, 'Check and save'), isTrue);
    await t.enterText(find.byType(TextField), 'sk-ant-x');
    await t.ensureVisible(find.text(claudeWebSearchLabel));
    await t.tap(find.text(claudeWebSearchLabel));
    await t.pump();
    await t.ensureVisible(find.text('Check and save'));
    await t.tap(find.text('Check and save'));
    await t.pumpAndSettle();
    expect(s.calls, contains('key claude sk-ant-x model claude-sonnet-5-5 web true'));
    expect(find.text(claudePrivacyNotice), findsOneWidget);
    await t.tap(find.text('OK, continue'));
    expect(saved, isTrue);
  });

  testWidgets('Settings, Gemini in use: tapping Claude API key switches to it', (t) async {
    final s = FakeAppState(services);
    await t.pumpWidget(app(s, const SettingsScreen()));
    await t.tap(find.text('Claude API key'));
    await t.pump();
    expect(s.calls, contains('provider claude'));
  });

  testWidgets('Settings, Claude in use: the model shows, Change model picks another, Remove clears the key', (t) async {
    final s = FakeAppState(services)
      ..provider = 'claude'
      ..claudeModel = 'claude-sonnet-5-5';
    await t.pumpWidget(app(s, const SettingsScreen()));
    expect(find.text('Model: Sonnet 5.5'), findsWidgets);
    expect(find.text('Gemini (free)'), findsOneWidget);
    await t.tap(find.text('Change model'));
    await t.pumpAndSettle();
    await t.tap(find.text('Opus 5.5').last);
    await t.pumpAndSettle();
    expect(s.calls, contains('model claude-opus-5-5'));
    await t.tap(find.text('Remove'));
    await t.pump();
    expect(s.calls, contains('remove key claude'));
  });

  testWidgets('Settings: Claude chosen with no key shows the Claude key setup', (t) async {
    final s = FakeAppState(services, provider: false)..provider = 'claude';
    await t.pumpWidget(app(s, const SettingsScreen()));
    expect(find.text(claudeBillingLine), findsOneWidget);
  });

  testWidgets('onboarding: Claude API key can be chosen, and its key step follows', (t) async {
    final s = FakeAppState(services, provider: false, onboarded: false);
    await t.pumpWidget(app(s, const Onboarding()));
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    await t.tap(find.text('Claude API key'));
    await t.pump();
    expect(s.calls, contains('provider claude'));
    await t.tap(find.text('Next'));
    await t.pumpAndSettle();
    expect(find.text('Your Claude API key'), findsOneWidget);
    expect(find.text(claudeBillingLine), findsOneWidget);
  });

  testWidgets('claude key setup golden', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final s = FakeAppState(services, provider: false);
    await t.pumpWidget(setup(s));
    await t.tap(find.text('Sonnet 5.5'));
    await t.pump();
    await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/claude_key_setup.png'));
  });
}
