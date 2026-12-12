import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/main.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/key_setup.dart';
import 'package:intbook/ui/post_card.dart';
import 'package:intbook/ui/settings_screen.dart';
import 'package:intbook/ui/theme.dart';

import '../support/fake_app_state.dart';

void main() {
  late AppServices services;
  setUp(() async => services = await testServices());
  tearDown(() => services.repo.db.close());

  Widget app(AppState s, Widget home) => AppScope(state: s, child: MaterialApp(theme: intbookTheme(Brightness.dark), home: home));

  testWidgets('key setup: open AI Studio, paste, check and save, then the privacy notice', (t) async {
    final opened = <Uri>[];
    openLink = (u) async {
      opened.add(u);
      return true;
    };
    addTearDown(() => openLink = defaultOpenLink);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': ' AIzaPASTED \n'};
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final s = FakeAppState(services, provider: false);
    var saved = false;
    await t.pumpWidget(app(s, Scaffold(body: SingleChildScrollView(child: KeySetup(onSaved: () => saved = true)))));
    await t.tap(find.text('Get my free key'));
    expect(opened, [Uri.parse(aiStudioKeyUrl)]);
    await t.tap(find.text('Paste key'));
    await t.pump();
    expect(find.text(' AIzaPASTED \n'), findsNothing); // shown trimmed
    expect(find.text('AIzaPASTED'), findsOneWidget);
    await t.tap(find.text('Check and save'));
    await t.pump();
    expect(s.calls, contains('key gemini AIzaPASTED'));
    expect(find.textContaining("On Google's free tier"), findsOneWidget);
    await t.tap(find.text('OK, continue'));
    expect(saved, isTrue);
  });

  testWidgets('saving a key in Settings shows the privacy notice, then Key saved (M8 review C-1)', (t) async {
    final s = FakeAppState(services, provider: false);
    await t.pumpWidget(app(s, const SettingsScreen()));
    await t.enterText(find.byType(TextField), 'AIzaTYPED');
    await t.tap(find.text('Check and save'));
    await t.pumpAndSettle();
    expect(find.textContaining("On Google's free tier"), findsOneWidget);
    await t.ensureVisible(find.text('OK, continue'));
    await t.tap(find.text('OK, continue'));
    await t.pumpAndSettle();
    expect(find.text('Key saved', skipOffstage: false), findsOneWidget); // the card shrank; it may sit above the view
    expect(find.textContaining("On Google's free tier", skipOffstage: false), findsNothing);
  });

  testWidgets('Settings: sections, coming-later choices, theme and language', (t) async {
    final s = FakeAppState(services);
    await t.pumpWidget(app(s, const SettingsScreen()));
    expect(find.text('Gemini (free)'), findsOneWidget);
    expect(find.text('Coming in a later version'), findsOneWidget); // Claude API key (M10)
    expect(find.text('Needs setup at release'), findsOneWidget); // My Claude Code without a GitHub client id
    expect(find.text('Key saved'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Arabic'), 200);
    await t.tap(find.text('Arabic'));
    await t.pump();
    expect(s.calls, contains('language ar'));
    await t.scrollUntilVisible(find.text('Light'), 200);
    await t.tap(find.text('Light'));
    await t.pump();
    expect(s.calls, contains('theme light'));
    await t.scrollUntilVisible(find.text('Export library'), 200);
    expect(find.text('Import library'), findsOneWidget);
  });

  testWidgets('the app follows the theme choice', (t) async {
    final s = FakeAppState(services);
    await t.pumpWidget(IntBookApp(s));
    expect(Theme.of(t.element(find.text('IntBook'))).brightness, Brightness.dark);
    await s.setTheme(ThemeChoice.light);
    await t.pumpAndSettle();
    expect(Theme.of(t.element(find.text('IntBook'))).brightness, Brightness.light);
  });

  testWidgets('Library gear opens Settings', (t) async {
    await t.pumpWidget(IntBookApp(FakeAppState(services)));
    await t.tap(find.text('Library'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('Export library saves a dated zip', (t) async {
    final saved = <String>[];
    saveArchiveFile = (name, bytes) async {
      saved.add('$name ${bytes.length}');
      return Uri.parse('content://downloads/$name');
    };
    addTearDown(() => saveArchiveFile = defaultSaveArchiveFile);
    final dated = await testServices(now: () => DateTime.utc(2026, 12, 12, 10));
    addTearDown(() => dated.repo.db.close());
    final s = FakeAppState(dated);
    await t.pumpWidget(app(s, const SettingsScreen()));
    await t.scrollUntilVisible(find.text('Export library'), 200);
    await t.ensureVisible(find.text('Export library'));
    await t.pumpAndSettle();
    await t.tap(find.text('Export library'));
    await t.pumpAndSettle();
    expect(saved, ['intbook-library-2026-12-12.zip 3']);
    expect(find.text('Library exported.'), findsOneWidget);
  });

  testWidgets('Import library asks first, then replaces and says how it went', (t) async {
    pickArchiveFile = () async => [1, 2, 3, 4];
    addTearDown(() => pickArchiveFile = defaultPickArchiveFile);
    final s = FakeAppState(services);
    await t.pumpWidget(app(s, const SettingsScreen()));
    await t.scrollUntilVisible(find.text('Import library'), 200);
    await t.ensureVisible(find.text('Import library'));
    await t.pumpAndSettle();
    await t.tap(find.text('Import library'));
    await t.pumpAndSettle();
    expect(find.text('This replaces the library on this phone: books, progress and posts.'), findsOneWidget);
    await t.tap(find.text('Replace'));
    await t.pumpAndSettle();
    expect(s.calls, contains('import 4'));
    expect(find.text('Library imported.'), findsOneWidget);
  });

  testWidgets('a failed export or an unreadable file says so (M8 review I-2)', (t) async {
    saveArchiveFile = (name, bytes) async => throw Exception('disk full');
    pickArchiveFile = () async => throw const FileSystemException('gone');
    addTearDown(() {
      saveArchiveFile = defaultSaveArchiveFile;
      pickArchiveFile = defaultPickArchiveFile;
    });
    await t.pumpWidget(app(FakeAppState(services), const SettingsScreen()));
    for (final (label, message) in [('Export library', "Couldn't export the library. Try again."), ('Import library', "Couldn't read that file.")]) {
      await t.scrollUntilVisible(find.text(label), 200);
      await t.ensureVisible(find.text(label));
      await t.pumpAndSettle();
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      if (label == 'Import library') {
        await t.tap(find.text('Replace'));
        await t.pumpAndSettle();
      }
      expect(find.text(message), findsOneWidget);
      ScaffoldMessenger.of(t.element(find.byType(SettingsScreen))).removeCurrentSnackBar();
      await t.pumpAndSettle();
    }
  });

  testWidgets('export shows a progress dialog that a tap outside cannot close (M8 review I-1)', (t) async {
    final done = Completer<Uint8List>();
    saveArchiveFile = (name, bytes) async => Uri.parse('content://x/$name');
    addTearDown(() => saveArchiveFile = defaultSaveArchiveFile);
    await t.pumpWidget(app(_SlowExport(services, done.future), const SettingsScreen()));
    await t.scrollUntilVisible(find.text('Export library'), 200);
    await t.ensureVisible(find.text('Export library'));
    await t.pumpAndSettle();
    await t.tap(find.text('Export library'));
    await t.pump();
    expect(find.text('Packing your library…'), findsOneWidget);
    await t.tapAt(const Offset(5, 5));
    await t.pump();
    expect(find.text('Packing your library…'), findsOneWidget);
    done.complete(Uint8List(3));
    await t.pumpAndSettle();
    expect(find.text('Packing your library…'), findsNothing);
    expect(find.text('Library exported.'), findsOneWidget);
  });

  testWidgets('settings golden', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(FakeAppState(services), const SettingsScreen()));
    await expectLater(find.byType(SettingsScreen), matchesGoldenFile('goldens/settings.png'));
  });
}

class _SlowExport extends FakeAppState {
  _SlowExport(super.services, this.bytes);
  final Future<Uint8List> bytes;
  @override
  Future<Uint8List> exportBytes() => bytes;
}
