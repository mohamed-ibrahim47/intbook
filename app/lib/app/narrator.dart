import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'natural_voice.dart';
import 'speech_maker.dart';

/// Reads reels aloud (design §5.4).
abstract class Narrator {
  /// Completes when the speech ends. False when there is no voice for [language] (nothing said).
  Future<bool> speak(String text, String language);
  Future<void> stop();

  /// [text] is likely to be spoken soon.
  void prepare(String text, String language) {}
}

/// The phone's own voice.
class FlutterTtsNarrator extends Narrator {
  FlutterTtsNarrator([FlutterTts? tts]) : _tts = tts ?? FlutterTts();

  final FlutterTts _tts;
  final _available = <String, bool>{};
  bool _ready = false;

  /// Bumped by stop(): a speak still waiting on an earlier platform call gives up instead of
  /// talking over the next reel (review I-1).
  int _gen = 0;

  /// Post language → TTS voice.
  static String voiceFor(String language) => switch (language) { 'en' => 'en-US', 'ar' => 'ar', _ => language };

  @override
  Future<bool> speak(String text, String language) async {
    final gen = _gen;
    try {
      if (!_ready) {
        await _tts.awaitSpeakCompletion(true);
        _ready = true;
      }
      final voice = voiceFor(language);
      final ok = _available[voice] ??= (await _tts.isLanguageAvailable(voice)) == true;
      if (!ok || gen != _gen) return false;
      await _tts.setLanguage(voice);
      if (gen != _gen) return false;
      await _tts.speak(text);
      return true;
    } on Object {
      return false; // a missing engine never blocks a reel: it plays silently on caption timing
    }
  }

  @override
  Future<void> stop() async {
    _gen++;
    try {
      await _tts.stop();
    } on Object {
      // nothing to stop
    }
  }
}

/// Plays one sound file at a time.
abstract class SoundOut {
  /// Completes when the sound ends or is stopped.
  Future<void> play(String path);
  Future<void> stop();
}

class AudioPlayersOut implements SoundOut {
  AudioPlayer? _player;
  Completer<void>? _ended;

  void _end() {
    final e = _ended;
    _ended = null;
    if (e != null && !e.isCompleted) e.complete();
  }

  @override
  Future<void> play(String path) async {
    final player = _player ??= AudioPlayer()..onPlayerComplete.listen((_) => _end());
    _end();
    final ended = _ended = Completer<void>();
    await player.play(DeviceFileSource(path));
    return ended.future;
  }

  @override
  Future<void> stop() async {
    _end();
    await _player?.stop();
  }
}

/// The natural voice when it is on this phone and switched on; otherwise, or when it fails, the phone's own.
class ReelNarrator extends Narrator {
  ReelNarrator({required this.voice, required this.maker, Narrator? phone, SoundOut? out})
      : phone = phone ?? FlutterTtsNarrator(),
        out = out ?? AudioPlayersOut();

  final NaturalVoice voice;
  final SpeechMaker maker;
  final Narrator phone;
  final SoundOut out;

  /// Bumped by stop(), so speech still being made is not played over the next reel.
  int _gen = 0;

  @override
  Future<bool> speak(String text, String language) async {
    final gen = _gen;
    if (voice.active) {
      try {
        final file = await maker.make(text, language, voice.speaker, urgent: true);
        if (gen != _gen) return false;
        if (file != null) {
          await out.play(file);
          return true;
        }
      } on Object {
        if (gen != _gen) return false;
      }
    }
    return phone.speak(text, language);
  }

  @override
  void prepare(String text, String language) {
    if (voice.active) unawaited(maker.make(text, language, voice.speaker));
  }

  @override
  Future<void> stop() async {
    _gen++;
    maker.clearWaiting();
    await phone.stop();
    try {
      await out.stop();
    } on Object {
      // nothing to stop
    }
  }
}
