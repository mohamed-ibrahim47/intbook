import 'dart:async';

import 'package:intbook/app/narrator.dart';

/// Records every call; each speak() finishes only when the test completes it (or returns false
/// at once when [voice] is off).
class FakeNarrator implements Narrator {
  FakeNarrator({this.voice = true});
  bool voice;
  final said = <(String, String)>[];
  final pending = <Completer<bool>>[];
  int stops = 0;
  final prepared = <String>[];

  @override
  void prepare(String text, String language) => prepared.add(text);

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
