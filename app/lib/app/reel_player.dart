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

/// Longest a scene waits for its speech: an engine error on Android never completes speak(), so
/// after this the scene moves on as if the voice had finished (review I-2).
Duration speechLimit(Duration reading) => reading * 2 + const Duration(seconds: 5);

/// Plays one reel: each scene is spoken and held for at least its reading time; the next scene
/// starts when both are over. Progress counts reading time, so "seen" (≥ 50 %, design §5.5) fires
/// once, half-way through. Pausing or disposing stops the voice and cancels everything pending.
class ReelPlayer extends ChangeNotifier {
  ReelPlayer({
    required this.scenes,
    required this.language,
    required this.narrator,
    required this.onSeen,
    this._muted = false,
    this.upNext,
    this.tick = const Duration(milliseconds: 100),
  })  : _times = [for (final s in scenes) readingTime(s.narration)],
        finished = scenes.isEmpty;

  final List<ReelScene> scenes;
  final String language;
  final Narrator narrator;
  final VoidCallback onSeen;

  /// The next reel's first line, prepared along with this reel so a swipe is not met by silence.
  final ({String text, String language})? upNext;
  bool _muted;
  bool get muted => _muted;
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
  Timer? _speechLimit;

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
    _speechLimit?.cancel();
    _inScene = Duration.zero; // resume replays the scene from the start of its speech
    await narrator.stop();
    if (!_disposed) notifyListeners();
  }

  /// Mute or unmute without losing the place: the current scene's speech restarts (or stops).
  void setMuted(bool value) {
    if (value == _muted) return;
    _muted = value;
    if (!playing) return;
    unawaited(narrator.stop());
    _startScene();
  }

  void _startScene() {
    final run = ++_run;
    _speechLimit?.cancel();
    _spoken = _muted;
    if (_muted) return;
    _speechLimit = Timer(speechLimit(_times[scene]), () => _speechDone(run));
    narrator.speak(scenes[scene].narration, language).then((_) => _speechDone(run), onError: (Object _) => _speechDone(run));
    if (scene + 1 < scenes.length) narrator.prepare(scenes[scene + 1].narration, language);
    final next = upNext;
    if (next != null) narrator.prepare(next.text, next.language);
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
      _speechLimit?.cancel();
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
    _speechLimit?.cancel();
    if (playing) unawaited(narrator.stop());
    playing = false;
    super.dispose();
  }
}

