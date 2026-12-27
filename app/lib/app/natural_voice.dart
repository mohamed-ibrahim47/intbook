import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../data/repository.dart';

/// One file of the voice model.
typedef VoiceFile = ({String name, int bytes, String sha256});

/// Supertonic 3 (Supertone, 31 languages, one model for English and Arabic) as packed for sherpa-onnx.
/// The revision is pinned and every file is checked, so the native code only ever loads these bytes.
const voiceUrl =
    'https://huggingface.co/csukuangfj2/sherpa-onnx-supertonic-3-tts-int8-2026-05-11/resolve/cca5a0e6c96e1d2c720986bf7e75fcc81dee3ae4';
const voiceFiles = <VoiceFile>[
  (name: 'tts.json', bytes: 8253, sha256: '42078d3aef1cd43ab43021f3c54f47d2d75ceb4e75f627f118890128b06a0d09'),
  (name: 'unicode_indexer.bin', bytes: 262144, sha256: '8402ca48e5189a8950138580b0fff64db6f072f24ac07cd54ba8b2fbb9883b30'),
  (name: 'voice.bin', bytes: 517168, sha256: '67d5209b0ee8ce6c74105ffbe12fe6a7628aea3b4ba2fcb308a4a67938a93ce8'),
  (name: 'duration_predictor.int8.onnx', bytes: 3700147, sha256: 'c3eb91414d5ff8a7a239b7fe9e34e7e2bf8a8140d8375ffb14718b1c639325db'),
  (name: 'vocoder.int8.onnx', bytes: 25991073, sha256: 'e923d60f53f95eb1ce235f1dc33ec56d9c057823c96fa6f8acf98f32b0da6152'),
  (name: 'text_encoder.int8.onnx', bytes: 36416150, sha256: 'c7befd5ea8c3119769e8a6c1486c4edc6a3bc8365c67621c881bbb774b9902ff'),
  (name: 'vector_estimator.int8.onnx', bytes: 78400833, sha256: '20cd86fa5c6effedfda0e7cffe5b0569ca401c440a0c3a1d72bf39286c0db3fd'),
];

/// The model's speakers, by number.
const speakerNames = ['Woman 1', 'Woman 2', 'Woman 3', 'Woman 4', 'Woman 5', 'Man 1', 'Man 2', 'Man 3', 'Man 4', 'Man 5'];
const defaultSpeaker = 5;

enum VoiceStatus { none, downloading, ready }

class _Stopped implements Exception {}

/// The natural reel voice on this phone: downloaded once (when the reader asks), then offline.
class NaturalVoice extends ChangeNotifier {
  NaturalVoice({required this.repo, required this.dir, this.client, this.files = voiceFiles, this.url = voiceUrl, this.retryWait = const Duration(seconds: 3)});

  final Repository repo;
  final Directory dir;
  final http.Client? client;
  final List<VoiceFile> files;
  final String url;
  final Duration retryWait;

  VoiceStatus status = VoiceStatus.none;
  double progress = 0;

  /// Why the last download stopped; '' = no problem.
  String error = '';
  int speaker = defaultSpeaker;

  /// False when the reader went back to the phone's voice (the download stays).
  bool on = true;

  /// Whether the Reels tab offers the download.
  bool offer = false;
  bool _loaded = false;
  int _run = 0;
  bool _disposed = false;

  bool get active => status == VoiceStatus.ready && on;
  int get totalBytes => files.fold(0, (a, f) => a + f.bytes);
  String get sizeText => '${(totalBytes / 1e6).round()} MB';

  File get _done => File(p.join(dir.path, 'complete'));
  File _file(VoiceFile f) => File(p.join(dir.path, f.name));

  /// Reads what is on the phone; a download that was cut off (the app was closed) goes on.
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    speaker = (int.tryParse(await repo.setting('voice.speaker') ?? '') ?? defaultSpeaker).clamp(0, speakerNames.length - 1);
    on = await repo.setting('voice.on') != '0';
    if (_done.existsSync() && files.every((f) => _file(f).existsSync() && _file(f).lengthSync() == f.bytes)) {
      status = VoiceStatus.ready;
    } else if (await repo.setting('voice.wanted') == '1') {
      unawaited(download());
    } else {
      offer = await repo.setting('voice.offer') != '0';
    }
    notifyListeners();
  }

  Future<void> download() async {
    if (status != VoiceStatus.none) return;
    final run = ++_run;
    status = VoiceStatus.downloading;
    error = '';
    progress = 0;
    notifyListeners();
    final http.Client web = client ?? http.Client();
    try {
      await repo.setSetting('voice.wanted', '1');
      dir.createSync(recursive: true);
      var before = 0;
      for (final f in files) {
        await _fetch(web, f, before, run);
        before += f.bytes;
      }
      await _done.writeAsString('ok');
      status = VoiceStatus.ready;
      offer = false;
      on = true;
      await repo.setSetting('voice.on', '1');
    } on _Stopped {
      return; // cancel() or remove() already set the state
    } on Object {
      if (run != _run) return;
      status = VoiceStatus.none;
      offer = true;
      error = "The voice couldn't be downloaded. Check the connection and free space, then try again: it goes on where it stopped.";
    } finally {
      if (client == null) web.close();
    }
    notifyListeners();
  }

  /// One file, resumed from what is already here; three tries.
  Future<void> _fetch(http.Client web, VoiceFile f, int before, int run) async {
    final target = _file(f);
    if (target.existsSync() && target.lengthSync() == f.bytes) return _show(before + f.bytes, run);
    final part = File('${target.path}.part');
    for (var attempt = 1;; attempt++) {
      try {
        var have = part.existsSync() ? part.lengthSync() : 0;
        if (have > f.bytes) {
          part.deleteSync();
          have = 0;
        }
        if (have < f.bytes) {
          final request = http.Request('GET', Uri.parse('$url/${f.name}'));
          if (have > 0) request.headers['Range'] = 'bytes=$have-';
          final res = await web.send(request).timeout(const Duration(seconds: 30));
          if (res.statusCode != 200 && res.statusCode != 206) throw HttpException('HTTP ${res.statusCode}');
          if (res.statusCode == 200) have = 0; // the server sent the whole file
          final out = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
          try {
            await for (final bytes in res.stream.timeout(const Duration(seconds: 30))) {
              if (run != _run) throw _Stopped();
              out.add(bytes);
              have += bytes.length;
              if (have > f.bytes) throw const HttpException('too long');
              _show(before + have, run);
            }
            await out.flush();
          } finally {
            await out.close();
          }
        }
        if (run != _run) throw _Stopped();
        if (part.lengthSync() != f.bytes) throw const HttpException('cut off');
        if ('${await sha256.bind(part.openRead()).first}' != f.sha256) {
          part.deleteSync();
          throw const HttpException('wrong checksum');
        }
        part.renameSync(target.path);
        return;
      } on _Stopped {
        rethrow;
      } on Object {
        if (attempt >= 3) rethrow;
        await Future<void>.delayed(retryWait * attempt);
        if (run != _run) throw _Stopped();
      }
    }
  }

  void _show(int bytes, int run) {
    if (run != _run) throw _Stopped();
    final next = totalBytes == 0 ? 1.0 : bytes / totalBytes;
    if (next - progress < 0.01 && next < 1) return; // at most ~100 repaints
    progress = next;
    notifyListeners();
  }

  /// Stops a download; what arrived stays for next time.
  Future<void> cancel() async {
    if (status != VoiceStatus.downloading) return;
    _run++;
    status = VoiceStatus.none;
    notifyListeners();
    await repo.setSetting('voice.wanted', '0');
  }

  /// Deletes the voice from the phone.
  Future<void> remove() async {
    _run++;
    status = VoiceStatus.none;
    offer = false;
    notifyListeners();
    await repo.setSetting('voice.wanted', '0');
    await repo.setSetting('voice.offer', '0');
    for (final f in [_done, for (final f in files) ...[_file(f), File('${_file(f).path}.part')]]) {
      try {
        if (f.existsSync()) f.deleteSync();
      } on FileSystemException {
        // still in use: it is replaced or deleted next time
      }
    }
  }

  Future<void> hideOffer() async {
    offer = false;
    notifyListeners();
    await repo.setSetting('voice.offer', '0');
  }

  Future<void> setSpeaker(int n) async {
    speaker = n;
    notifyListeners();
    await repo.setSetting('voice.speaker', '$n');
  }

  Future<void> setOn(bool value) async {
    on = value;
    notifyListeners();
    await repo.setSetting('voice.on', value ? '1' : '0');
  }

  @override
  void dispose() {
    _disposed = true;
    _run++;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }
}
