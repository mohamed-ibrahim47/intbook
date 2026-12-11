import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/narrator.dart';
import 'package:intbook/app/reel_player.dart';
import 'package:intbook/core/post.dart';

/// Records every call; each speak() finishes only when the test completes it (or returns false
/// at once when [voice] is off).
class FakeNarrator implements Narrator {
  FakeNarrator({this.voice = true});
  bool voice;
  final said = <(String, String)>[];
  final pending = <Completer<bool>>[];
  int stops = 0;

  @override
  Future<bool> speak(String text, String language) {
    said.add((text, language));
    if (!voice) return Future.value(false);
    final c = Completer<bool>();
    pending.add(c);
    return c.future;
  }

  void finish() => pending.removeAt(0).complete(true);

  @override
  Future<void> stop() async => stops++;
}

ReelScene scene(String words) => ReelScene(caption: words, narration: words);

/// 10 words = 4 s of reading time.
final tenWords = List.filled(10, 'word').join(' ');

void main() {
  test('reading time: 2.5 words a second, never under the minimum', () {
    expect(readingTime(tenWords), const Duration(seconds: 4));
    expect(readingTime('short'), minSceneTime);
    expect(readingTime(''), minSceneTime);
  });

  test('voices: en uses en-US, ar uses ar', () {
    expect(FlutterTtsNarrator.voiceFor('en'), 'en-US');
    expect(FlutterTtsNarrator.voiceFor('ar'), 'ar');
    expect(FlutterTtsNarrator.voiceFor('de'), 'de');
  });

  testWidgets('scenes play in order; the next waits for speech and the minimum time', (t) async {
    final n = FakeNarrator();
    final p = ReelPlayer(scenes: [scene('one $tenWords'), scene('two $tenWords')], language: 'en', narrator: n, onSeen: () {});
    addTearDown(p.dispose);
    unawaited(p.play());
    await t.pump();
    expect(n.said.map((s) => s.$1.split(' ').first), ['one']);
    n.finish(); // speech ends at once, but the scene holds for its reading time
    await t.pump(const Duration(seconds: 2));
    expect(p.scene, 0);
    await t.pump(const Duration(seconds: 3));
    expect(p.scene, 1);
    expect(n.said.map((s) => s.$1.split(' ').first), ['one', 'two']);
    await t.pump(const Duration(seconds: 10)); // reading time over, speech still going
    expect(p.finished, isFalse);
    n.finish();
    await t.pump(const Duration(milliseconds: 200));
    expect(p.finished, isTrue);
    expect(p.progress, 1);
  });

  testWidgets('seen fires once when half is watched, never before', (t) async {
    final n = FakeNarrator(voice: false);
    var seen = 0;
    final p = ReelPlayer(scenes: [scene(tenWords), scene(tenWords)], language: 'en', narrator: n, onSeen: () => seen++);
    addTearDown(p.dispose);
    unawaited(p.play());
    await t.pump(const Duration(milliseconds: 3800));
    expect(seen, 0);
    await t.pump(const Duration(milliseconds: 600));
    expect(seen, 1);
    await t.pump(const Duration(seconds: 10));
    expect(seen, 1);
    expect(p.finished, isTrue);
  });

  testWidgets('no voice for the language: plays silently on caption timing', (t) async {
    final n = FakeNarrator(voice: false);
    final p = ReelPlayer(scenes: [scene(tenWords), scene('end')], language: 'ar', narrator: n, onSeen: () {});
    addTearDown(p.dispose);
    unawaited(p.play());
    await t.pump(const Duration(milliseconds: 4200));
    expect(p.scene, 1);
    expect(n.said.last.$2, 'ar');
    p.dispose(); // the harness checks for live timers before tear-downs run
  });

  testWidgets('zero scenes: finished, full, not seen; a short scene holds the minimum', (t) async {
    var seen = 0;
    final empty = ReelPlayer(scenes: const [], language: 'en', narrator: FakeNarrator(), onSeen: () => seen++);
    addTearDown(empty.dispose);
    await empty.play();
    expect((empty.finished, empty.progress, seen), (true, 1.0, 0));

    final n = FakeNarrator(voice: false);
    final p = ReelPlayer(scenes: [scene('hi')], language: 'en', narrator: n, onSeen: () {});
    addTearDown(p.dispose);
    unawaited(p.play());
    await t.pump(const Duration(seconds: 2));
    expect(p.finished, isFalse);
    await t.pump(const Duration(milliseconds: 700));
    expect(p.finished, isTrue);
  });

  testWidgets('pause stops the voice and freezes progress; play resumes the scene', (t) async {
    final n = FakeNarrator();
    final p = ReelPlayer(scenes: [scene(tenWords), scene(tenWords)], language: 'en', narrator: n, onSeen: () {});
    addTearDown(p.dispose);
    unawaited(p.play());
    await t.pump(const Duration(seconds: 1));
    await p.pause();
    expect(n.stops, 1);
    final at = p.progress;
    await t.pump(const Duration(seconds: 10));
    expect(p.progress, at);
    expect(p.playing, isFalse);
    unawaited(p.play());
    await t.pump();
    expect(n.said, hasLength(2)); // the scene is spoken again from its start
    expect(p.scene, 0);
    p.dispose();
  });

  testWidgets('after dispose nothing fires, even when the old speech completes', (t) async {
    final n = FakeNarrator();
    var seen = 0;
    final p = ReelPlayer(scenes: [scene('a'), scene('b')], language: 'en', narrator: n, onSeen: () => seen++);
    unawaited(p.play());
    await t.pump(const Duration(seconds: 1));
    p.dispose();
    expect(n.stops, 1);
    n.finish();
    await t.pump(const Duration(seconds: 10));
    expect(seen, 0);
    expect(n.said, hasLength(1));
  });

  testWidgets('muted: the narrator is never asked', (t) async {
    final n = FakeNarrator();
    final p = ReelPlayer(scenes: [scene('a')], language: 'en', narrator: n, onSeen: () {}, muted: true);
    addTearDown(p.dispose);
    unawaited(p.play());
    await t.pump(const Duration(seconds: 3));
    expect(n.said, isEmpty);
    expect(p.finished, isTrue);
  });
}
