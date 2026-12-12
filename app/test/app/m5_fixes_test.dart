import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/narrator.dart';
import 'package:intbook/app/reel_player.dart';
import 'package:intbook/core/post.dart';

import '../support/fake_narrator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter_tts');

  group('I-1: a stopped narrator never speaks late', () {
    late List<String> calls;
    late Completer<void> languageGate;

    setUp(() {
      calls = [];
      languageGate = Completer<void>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
        calls.add(c.method);
        if (c.method == 'setLanguage') await languageGate.future;
        if (c.method == 'isLanguageAvailable') return true;
        return 1;
      });
    });
    tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

    test('stop() while speak() waits for setLanguage: the speech is dropped', () async {
      final n = FlutterTtsNarrator();
      final said = n.speak('old reel, next sentence', 'en');
      await pumpEventQueue();
      expect(calls, contains('setLanguage'));
      await n.stop();
      languageGate.complete();
      expect(await said, isFalse);
      expect(calls, isNot(contains('speak')));
    });

    test('a speak after the stop goes through', () async {
      languageGate.complete();
      final n = FlutterTtsNarrator();
      await n.stop();
      expect(await n.speak('new reel', 'en'), isTrue);
      expect(calls, contains('speak'));
    });
  });

  testWidgets('I-2: speech that never ends cannot freeze the reel', (t) async {
    final n = FakeNarrator(); // never completes unless told
    final p = ReelPlayer(
        scenes: const [ReelScene(caption: 'a', narration: 'a'), ReelScene(caption: 'b', narration: 'b')],
        language: 'ar',
        narrator: n,
        onSeen: () {});
    unawaited(p.play());
    final limit = speechLimit(minSceneTime);
    await t.pump(limit - const Duration(seconds: 1));
    expect(p.scene, 0);
    await t.pump(const Duration(seconds: 2));
    expect(p.scene, 1);
    p.dispose();
  });

  testWidgets('I-3: changing mute mid-reel keeps the place', (t) async {
    final n = FakeNarrator(voice: false);
    final p = ReelPlayer(
        scenes: const [ReelScene(caption: 'a', narration: 'one'), ReelScene(caption: 'b', narration: 'two')],
        language: 'en',
        narrator: n,
        onSeen: () {});
    unawaited(p.play());
    await t.pump(const Duration(milliseconds: 2700));
    expect(p.scene, 1);
    p.setMuted(true);
    p.setMuted(false);
    await t.pump();
    expect(p.scene, 1);
    expect(n.said.map((s) => s.$1), ['one', 'two', 'two']);
    p.dispose();
  });
}
