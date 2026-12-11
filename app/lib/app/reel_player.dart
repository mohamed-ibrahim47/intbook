import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../core/post.dart';
import 'narrator.dart';

const minSceneTime = Duration(milliseconds: 2500);

/// How long a scene stays up: its narration at 2.5 words a second, never under [minSceneTime].
Duration readingTime(String text) {
  final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  final ms = words * 400;
  return ms < minSceneTime.inMilliseconds ? minSceneTime : Duration(milliseconds: ms);
}

/// Plays one reel: each scene is spoken and held for at least its reading time; the next scene
/// starts when both are over. Progress counts reading time, so "seen" (≥ 50 %, design §5.5) fires
/// once, half-way through. Pausing or disposing stops the voice and cancels everything pending.
class ReelPlayer extends ChangeNotifier {
  ReelPlayer({
    required this.scenes,
    required this.language,
    required this.narrator,
    required this.onSeen,
    this.muted = false,
    this.tick = const Duration(milliseconds: 100),
  })  : _times = [for (final s in scenes) readingTime(s.narration)],
        finished = scenes.isEmpty;

  final List<ReelScene> scenes;
  final String language;
  final Narrator narrator;
  final VoidCallback onSeen;
  final bool muted;
  final Duration tick;
  final List<Duration> _times;

  int scene = 0;
  bool playing = false;
  bool finished;

  Duration _before = Duration.zero; // reading time of the scenes already done
  Duration _inScene = Duration.zero;
  bool _spoken = false;
  bool _seenFired = false;
  bool _disposed = false;
  int _run = 0; // bumps on pause/dispose/next scene, so stale speech callbacks are ignored
  Timer? _ticker;

  Duration get total => _times.fold(Duration.zero, (a, b) => a + b);
  Duration get elapsed => finished ? total : _before + _inScene;
  double get progress => total == Duration.zero ? 1 : math.min(1, elapsed.inMicroseconds / total.inMicroseconds);

  Future<void> play() async {
    if (_disposed || finished || playing) return;
    playing = true;
    _ticker = Timer.periodic(tick, (_) => _onTick());
    _startScene();
    notifyListeners();
  }

  Future<void> pause() async {
    if (!playing) return;
    playing = false;
    _run++;
    _ticker?.cancel();
    _inScene = Duration.zero; // resume replays the scene from the start of its speech
    await narrator.stop();
    if (!_disposed) notifyListeners();
  }

  void _startScene() {
    final run = ++_run;
    _spoken = muted;
    if (muted) return;
    narrator.speak(scenes[scene].narration, language).then((_) => _speechDone(run), onError: (Object _) => _speechDone(run));
  }

  void _speechDone(int run) {
    if (run != _run || _disposed) return;
    _spoken = true;
    _maybeNext();
  }

  void _onTick() {
    if (!playing || _disposed) return;
    final cap = _times[scene];
    _inScene += tick;
    if (_inScene > cap) _inScene = cap;
    _maybeNext();
    _checkSeen();
    notifyListeners();
  }

  void _maybeNext() {
    if (!playing || !_spoken || _inScene < _times[scene]) return;
    _before += _times[scene];
    _inScene = Duration.zero;
    if (scene + 1 >= scenes.length) {
      finished = true;
      playing = false;
      _ticker?.cancel();
      _run++;
    } else {
      scene++;
      _startScene();
    }
    _checkSeen();
    notifyListeners();
  }

  void _checkSeen() {
    if (_seenFired || scenes.isEmpty || progress < 0.5) return;
    _seenFired = true;
    onSeen();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _run++;
    _ticker?.cancel();
    if (playing) unawaited(narrator.stop());
    playing = false;
    super.dispose();
  }
}
