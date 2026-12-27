// Runs the app's own voice code with the real model on this PC (not part of the test suite).
//   flutter test tool/voice_check.dart --dart-define=MODEL=<dir> --dart-define=LIB=<dir with the dll> --dart-define=OUT=<dir>
// With LIVE=1 it also downloads the small files from Hugging Face, resuming one of them.
import 'dart:ffi' show DynamicLibrary;
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/io_client.dart';
import 'package:intbook/app/natural_voice.dart';
import 'package:intbook/app/speech_maker.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  const model = String.fromEnvironment('MODEL'), lib = String.fromEnvironment('LIB'), out = String.fromEnvironment('OUT');

  test('speaks English and Arabic', () async {
    // Windows has an older onnxruntime.dll in System32: load the right one first.
    DynamicLibrary.open('$lib\\onnxruntime.dll');
    final maker = IsolateSpeechMaker(model: Directory(model), cache: Directory(out), library: lib);
    for (final (text, lang, who) in [
      ('A consumer group splits the partitions, so each message is read once.', 'en', 5),
      ('A consumer group splits the partitions, so each message is read once.', 'en', 0),
      ('كل partition يقرأه consumer واحد فقط، لهذا لا تتكرر الرسائل.', 'ar', 5),
    ]) {
      final w = Stopwatch()..start();
      final path = await maker.make(text, lang, who);
      expect(path, isNotNull);
      // ignore: avoid_print
      print('$lang/$who: ${File(path!).lengthSync()} bytes in ${w.elapsedMilliseconds} ms -> $path');
    }
    // Deleting the voice while it is speaking must not leave anyone waiting.
    final cut = maker.make('This one is interrupted while it is being made, so it never gets finished at all.', 'en', 1);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    maker.close();
    expect(await cut.timeout(const Duration(seconds: 20)), isNull);
    expect(await maker.make('And it starts again.', 'en', 1), isNotNull);
    maker.close();
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('downloads from Hugging Face, resuming', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    final dir = Directory('$out/download')..createSync(recursive: true);
    final small = voiceFiles.where((f) => f.bytes < 5e6).toList();
    File('${dir.path}/duration_predictor.int8.onnx.part')
        .writeAsBytesSync(File('$model/duration_predictor.int8.onnx').readAsBytesSync().sublist(0, 1000000));
    final v = NaturalVoice(repo: repo, dir: dir, files: small, client: IOClient(HttpOverrides.runWithHttpOverrides(HttpClient.new, _Real())));
    await v.download();
    expect(v.error, '');
    expect(v.status, VoiceStatus.ready);
    await repo.db.close();
  }, skip: const String.fromEnvironment('LIVE') != '1');
}

class _Real extends HttpOverrides {}
