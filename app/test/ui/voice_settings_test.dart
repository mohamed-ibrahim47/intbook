import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/natural_voice.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/reels_screen.dart';
import 'package:intbook/ui/theme.dart';
import 'package:intbook/ui/voice_settings.dart';

import '../support/fake_app_state.dart';
import '../support/fake_narrator.dart';
import 'reels_screen_test.dart' show reel;

void main() {
  late AppServices services;
  setUp(() async => services = await testServices());
  tearDown(() => services.repo.db.close());

  Widget app(FakeAppState s, Widget home) =>
      AppScope(state: s, child: MaterialApp(theme: intbookTheme(Brightness.dark), home: Scaffold(body: home)));

  testWidgets('settings: download, progress, then the speakers', (t) async {
    final s = FakeAppState(services);
    await t.pumpWidget(app(s, const VoiceSettings()));
    expect(find.textContaining('145 MB'), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);
    s.voice
      ..status = VoiceStatus.downloading
      ..progress = 0.42
      ..notifyListeners();
    await t.pump();
    expect(find.text('Downloading the voice, 42%'), findsOneWidget);
    s.voice
      ..status = VoiceStatus.ready
      ..notifyListeners();
    await t.pump();
    expect(find.text('Man 1'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
  });

  testWidgets('a reel offers the voice until it is on the phone, and prepares what comes next', (t) async {
    final s = FakeAppState(services, reels: [reel(1), reel(2)]);
    final n = FakeNarrator();
    s.voice.offer = true;
    await t.pumpWidget(app(s, ReelsScreen(narrator: n)));
    await t.pump();
    expect(find.text('Get a natural voice (145 MB)'), findsOneWidget);
    expect(n.prepared, ['r1 scene 2', 'r2 scene 1']);
    s.voice
      ..status = VoiceStatus.ready
      ..offer = false
      ..notifyListeners();
    await t.pump();
    expect(find.textContaining('Get a natural voice'), findsNothing);
    expect(find.textContaining('natural voice ·'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
