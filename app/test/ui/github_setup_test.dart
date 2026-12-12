import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/github_setup.dart';
import 'package:intbook/ui/post_card.dart';
import 'package:intbook/ui/settings_screen.dart';
import 'package:intbook/ui/theme.dart';

import '../support/fake_app_state.dart';

void main() {
  late AppServices services;
  setUp(() async => services = await testServices(githubClientId: 'cid'));
  tearDown(() => services.repo.db.close());

  Widget app(AppState s, Widget home) => AppScope(state: s, child: MaterialApp(theme: intbookTheme(Brightness.dark), home: home));

  testWidgets('sign in: the code to type, copy and open GitHub, then the privacy line and the command', (t) async {
    final opened = <Uri>[];
    openLink = (u) async {
      opened.add(u);
      return true;
    };
    addTearDown(() => openLink = defaultOpenLink);
    final copied = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final s = FakeAppState(services, provider: false);
    var done = false;
    await t.pumpWidget(app(s, Scaffold(body: SingleChildScrollView(child: GitHubSetup(onDone: () => done = true)))));
    await t.tap(find.text('Sign in with GitHub'));
    await t.pumpAndSettle();
    expect(s.calls, containsAllInOrder(['github start', 'github finish ABCD-1234']));
    expect(find.text(claudeCodePrivacyNotice), findsOneWidget);
    expect(find.text('/intbook next'), findsOneWidget);
    await t.tap(find.text('Open Claude Code'));
    expect(opened, [Uri.parse(claudeCodeUrl)]);
    await t.tap(find.byTooltip('Copy command'));
    expect(copied, ['/intbook next']);
    await t.tap(find.text('Done'));
    expect(done, isTrue);
  });

  testWidgets('while waiting the code shows, with Copy code and Open GitHub', (t) async {
    final s = _Waiting(services);
    await t.pumpWidget(app(s, const Scaffold(body: SingleChildScrollView(child: GitHubSetup()))));
    await t.tap(find.text('Sign in with GitHub'));
    await t.pump();
    expect(find.text('ABCD-1234'), findsOneWidget);
    expect(find.text('Copy code'), findsOneWidget);
    expect(find.text('Open GitHub'), findsOneWidget);
    expect(find.textContaining('Waiting for you to approve'), findsOneWidget);
  });

  testWidgets('a failed sign-in says why and offers to try again', (t) async {
    final s = FakeAppState(services, provider: false)..signInResult = 'Sign-in was cancelled on GitHub.';
    await t.pumpWidget(app(s, const Scaffold(body: SingleChildScrollView(child: GitHubSetup()))));
    await t.tap(find.text('Sign in with GitHub'));
    await t.pumpAndSettle();
    expect(find.text('Sign-in was cancelled on GitHub.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('Settings: My Claude Code needs setup without a client id, opens the sign-in with one', (t) async {
    final none = await testServices();
    addTearDown(() => none.repo.db.close());
    await t.pumpWidget(app(FakeAppState(none), const SettingsScreen()));
    expect(find.text('Needs setup at release'), findsOneWidget);
    await t.pumpWidget(app(FakeAppState(services), const SettingsScreen()));
    await t.pumpAndSettle();
    await t.tap(find.text('My Claude Code'));
    await t.pumpAndSettle();
    expect(find.byType(GitHubSetup), findsOneWidget);
  });

  testWidgets('Settings in Claude Code mode: status, Open Claude Code, and back to Gemini', (t) async {
    final s = FakeAppState(services)
      ..claudeCode = true
      ..ccStatus = 'Synced 09:30 · 20 new posts';
    await t.pumpWidget(app(s, const SettingsScreen()));
    expect(find.text('Synced 09:30 · 20 new posts'), findsOneWidget);
    expect(find.text('Open Claude Code'), findsOneWidget);
    await t.tap(find.text('Gemini (free)'));
    await t.pumpAndSettle();
    expect(s.calls, contains('use gemini'));
  });

  testWidgets('Settings in Claude Code mode with the token gone offers the sign-in again (M9 review I5)', (t) async {
    final s = FakeAppState(services, provider: false)..claudeCode = true;
    await t.pumpWidget(app(s, const SettingsScreen()));
    expect(find.text('Sign in with GitHub'), findsOneWidget);
    expect(find.text('Open Claude Code'), findsNothing);
  });

  testWidgets('github setup golden', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final s = _Waiting(services);
    await t.pumpWidget(app(s, Scaffold(appBar: AppBar(title: const Text('My Claude Code')), body: const SingleChildScrollView(padding: EdgeInsets.all(16), child: GitHubSetup()))));
    await t.tap(find.text('Sign in with GitHub'));
    await t.pump();
    await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/github_setup.png'));
  });
}

/// Sign-in that never finishes (the reader hasn't approved yet).
class _Waiting extends FakeAppState {
  _Waiting(super.services) : super(provider: false);
  @override
  Future<String?> finishGitHubSignIn(code, {Future<void> Function(Duration)? wait}) => Completer<String?>().future;
}
