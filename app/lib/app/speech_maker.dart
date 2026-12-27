import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// Turns text into a sound file.
abstract class SpeechMaker {
  /// The WAV file for [text], or null when it could not be made (or was dropped by [clearWaiting]).
  /// [urgent] goes before everything that is only being prepared.
  Future<String?> make(String text, String language, int speaker, {bool urgent = false});

  /// Forgets what has not been started yet.
  void clearWaiting();
}

/// What the voice should read: no Markdown marks, and no angle brackets (the model reads `<laugh>` as an
/// instruction, and book text is full of `List<String>`).
String speechText(String text) =>
    text.replaceAll(RegExp(r'[`*#<>_|~]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

typedef _Job = ({String key, String text, String language, int speaker, Completer<String?> done});

/// Supertonic 3 through sherpa-onnx, in its own isolate (making a sentence blocks for a second or more).
/// The model loads on first use; finished scenes are kept in [cache] for replays.
class IsolateSpeechMaker implements SpeechMaker {
  IsolateSpeechMaker({required this.model, required this.cache, this.library});

  final Directory model;
  final Directory cache;

  /// Where the native library is; null = the one inside the app.
  final String? library;

  static const keep = 60;

  final _waiting = <_Job>[];
  _Job? _now;
  Future<SendPort?>? _worker;
  Isolate? _isolate;

  @override
  Future<String?> make(String text, String language, int speaker, {bool urgent = false}) async {
    final clean = speechText(text);
    if (clean.isEmpty) return null;
    final key = '${sha1.convert(utf8.encode('$language|$speaker|$clean'))}';
    final file = File(p.join(cache.path, '$key.wav'));
    if (file.existsSync()) return file.path;
    if (_now?.key == key) return _now!.done.future;
    final queued = _waiting.where((j) => j.key == key).firstOrNull;
    final job = queued ?? (key: key, text: clean, language: language, speaker: speaker, done: Completer<String?>());
    _waiting.remove(job);
    _waiting.insert(urgent ? 0 : _waiting.length, job);
    unawaited(_next());
    return job.done.future;
  }

  @override
  void clearWaiting() {
    for (final j in _waiting) {
      j.done.complete(null);
    }
    _waiting.clear();
  }

  Future<void> _next() async {
    if (_now != null || _waiting.isEmpty) return;
    final job = _now = _waiting.removeAt(0);
    String? path;
    try {
      cache.createSync(recursive: true);
      _tidy();
      final worker = await (_worker ??= _start());
      if (worker != null) {
        final reply = ReceivePort();
        // A worker that is closed (or dies) answers null, so the queue never hangs on it.
        final isolate = _isolate!..addOnExitListener(reply.sendPort);
        worker.send((p.join(cache.path, '${job.key}.wav'), job.text, job.language, job.speaker, reply.sendPort));
        path = await reply.first as String?;
        isolate.removeOnExitListener(reply.sendPort);
      }
    } on Object {
      path = null;
    }
    _now = null;
    job.done.complete(path);
    unawaited(_next());
  }

  Future<SendPort?> _start() async {
    final ready = ReceivePort();
    _isolate = await Isolate.spawn(_speechWorker, (ready.sendPort, model.path, library), onExit: ready.sendPort);
    final port = await ready.first as SendPort?;
    if (port == null) _worker = null; // the model did not load: try again next time
    return port;
  }

  /// Keeps the newest scenes only.
  void _tidy() {
    final files = cache.listSync().whereType<File>().toList();
    if (files.length <= keep) return;
    final age = {for (final f in files) f: f.statSync().modified};
    files.sort((a, b) => age[a]!.compareTo(age[b]!));
    for (final f in files.take(files.length - keep)) {
      try {
        f.deleteSync();
      } on FileSystemException {
        // being played
      }
    }
  }

  void close() {
    clearWaiting();
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _worker = null;
  }
}

void _speechWorker((SendPort, String, String?) args) {
  final (ready, dir, library) = args;
  final sherpa.OfflineTts tts;
  try {
    sherpa.initBindings(library);
    String f(String name) => p.join(dir, name);
    tts = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
      model: sherpa.OfflineTtsModelConfig(
        supertonic: sherpa.OfflineTtsSupertonicModelConfig(
          durationPredictor: f('duration_predictor.int8.onnx'),
          textEncoder: f('text_encoder.int8.onnx'),
          vectorEstimator: f('vector_estimator.int8.onnx'),
          vocoder: f('vocoder.int8.onnx'),
          ttsJson: f('tts.json'),
          unicodeIndexer: f('unicode_indexer.bin'),
          voiceStyle: f('voice.bin'),
        ),
        numThreads: (Platform.numberOfProcessors ~/ 2).clamp(1, 4),
        debug: false,
      ),
    ));
  } on Object catch (e) {
    debugPrint('intbook voice did not load: $e');
    ready.send(null);
    return;
  }
  // More steps sound better and take longer. A phone that can't keep well ahead of the speech gets fewer.
  var steps = 8;
  final inbox = ReceivePort();
  ready.send(inbox.sendPort);
  inbox.listen((message) {
    final (path, text, language, speaker, reply) = message as (String, String, String, int, SendPort);
    try {
      final watch = Stopwatch()..start();
      final audio = tts.generateWithConfig(
        text: text,
        config: sherpa.OfflineTtsGenerationConfig(sid: speaker, speed: 1.05, numSteps: steps, extra: {'lang': language}),
      );
      final seconds = audio.sampleRate == 0 ? 0 : audio.samples.length / audio.sampleRate;
      if (seconds == 0) return reply.send(null);
      if (watch.elapsedMilliseconds / 1000 > seconds * 0.6) steps = 4;
      final part = '$path.part';
      if (!sherpa.writeWave(filename: part, samples: audio.samples, sampleRate: audio.sampleRate)) return reply.send(null);
      File(part).renameSync(path);
      reply.send(path);
    } on Object catch (e) {
      debugPrint('intbook voice failed: $e');
      reply.send(null);
    }
  });
}
