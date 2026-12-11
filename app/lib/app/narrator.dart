import 'package:flutter_tts/flutter_tts.dart';

/// The phone's own voice (design §5.4: reels are read aloud by the phone's TTS).
abstract class Narrator {
  /// Completes when the speech ends. False when there is no voice for [language] (nothing said).
  Future<bool> speak(String text, String language);
  Future<void> stop();
}

class FlutterTtsNarrator implements Narrator {
  FlutterTtsNarrator([FlutterTts? tts]) : _tts = tts ?? FlutterTts();

  final FlutterTts _tts;
  final _available = <String, bool>{};
  bool _ready = false;

  /// Post language → TTS voice.
  static String voiceFor(String language) => switch (language) { 'en' => 'en-US', 'ar' => 'ar', _ => language };

  @override
  Future<bool> speak(String text, String language) async {
    try {
      if (!_ready) {
        await _tts.awaitSpeakCompletion(true);
        _ready = true;
      }
      final voice = voiceFor(language);
      final ok = _available[voice] ??= (await _tts.isLanguageAvailable(voice)) == true;
      if (!ok) return false;
      await _tts.setLanguage(voice);
      await _tts.speak(text);
      return true;
    } on Object {
      return false; // a missing engine never blocks a reel: it plays silently on caption timing
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _tts.stop();
    } on Object {
      // nothing to stop
    }
  }
}
