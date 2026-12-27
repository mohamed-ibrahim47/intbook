import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intbook/app/narrator.dart';
import 'package:intbook/app/natural_voice.dart';
import 'package:intbook/app/speech_maker.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_narrator.dart';

final _bytes = {'a.bin': List.generate(1000, (i) => i % 251), 'b.bin': List.generate(3000, (i) => i % 13)};
final _files = [for (final e in _bytes.entries) (name: e.key, bytes: e.value.length, sha256: '${sha256.convert(e.value)}')];

class _Maker implements SpeechMaker {
  final asked = <String>[];
  Future<String?> Function(String text)? answer;
  int cleared = 0;

  @override
  Future<String?> make(String text, String language, int speaker, {bool urgent = false}) {
    asked.add('$text|$language|$speaker${urgent ? '|now' : ''}');
    return answer?.call(text) ?? Future.value('$text.wav');
  }

  @override
  void clearWaiting() => cleared++;
}

class _Out implements SoundOut {
  final played = <String>[];
  @override
  Future<void> play(String path) async => played.add(path);
  @override
  Future<void> stop() async {}
}

void main() {
  late Repository repo;
  late Directory dir;
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    dir = Directory.systemTemp.createTempSync('voice');
  });
  tearDown(() async {
    await repo.db.close();
    dir.deleteSync(recursive: true);
  });

  final ranges = <String>[];

  /// Serves the files; [cutAfter] ends the first answer for b.bin early, as a lost connection does.
  http.Client server({int? cutAfter, bool ignoreRange = false, Map<String, List<int>>? serve}) {
    ranges.clear();
    var cut = cutAfter;
    return MockClient.streaming((req, _) async {
      final name = req.url.pathSegments.last;
      final all = (serve ?? _bytes)[name]!;
      final range = req.headers['Range'];
      ranges.add('$name ${range ?? '-'}');
      final from = range == null || ignoreRange ? 0 : int.parse(range.substring(6, range.length - 1));
      var body = all.sublist(from);
      if (name == 'b.bin' && cut != null) {
        body = body.sublist(0, cut);
        cut = null;
      }
      return http.StreamedResponse(Stream.fromIterable([body]), from > 0 ? 206 : 200);
    });
  }

  NaturalVoice voice(http.Client c) => NaturalVoice(repo: repo, dir: dir, client: c, files: _files, url: 'https://x.test/m', retryWait: Duration.zero);

  test('downloads every file, then is ready after a restart without the network', () async {
    final v = voice(server());
    await v.load();
    expect((v.status, v.offer, v.active), (VoiceStatus.none, true, false));
    await v.download();
    expect((v.status, v.offer, v.active, v.progress), (VoiceStatus.ready, false, true, 1.0));
    expect(File('${dir.path}/b.bin').readAsBytesSync(), _bytes['b.bin']);
    final again = voice(MockClient((_) => throw StateError('no network')));
    await again.load();
    expect(again.active, isTrue);
  });

  for (final ignoreRange in [false, true]) {
    test('a cut connection goes on where it stopped (server ignores ranges: $ignoreRange)', () async {
      final v = voice(server(cutAfter: 700, ignoreRange: ignoreRange));
      await v.download();
      expect(v.status, VoiceStatus.ready);
      expect(ranges, ['a.bin -', 'b.bin -', 'b.bin bytes=700-']);
      expect(File('${dir.path}/b.bin').readAsBytesSync(), _bytes['b.bin']);
    });
  }

  test('a file with other contents is never used', () async {
    final v = voice(server(serve: {..._bytes, 'b.bin': List.filled(3000, 1)}));
    await v.download();
    expect(v.status, VoiceStatus.none);
    expect(v.error, contains("couldn't be downloaded"));
    expect(File('${dir.path}/b.bin').existsSync(), isFalse);
    final again = voice(server());
    await again.load(); // still wanted: it goes on by itself
    while (again.status == VoiceStatus.downloading) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(again.status, VoiceStatus.ready);
  });

  test('stopping a download keeps it stopped after a restart', () async {
    late NaturalVoice v;
    v = voice(MockClient.streaming((req, _) async {
      unawaited(v.cancel());
      return http.StreamedResponse(Stream.fromIterable([_bytes['a.bin']!]), 200);
    }));
    await v.download();
    expect(v.status, VoiceStatus.none);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final again = voice(server());
    await again.load();
    expect(again.status, VoiceStatus.none);
  });

  test('delete frees the space and stops offering', () async {
    final v = voice(server());
    await v.download();
    await v.remove();
    expect(dir.listSync(), isEmpty);
    expect((v.status, v.offer), (VoiceStatus.none, false));
  });

  group('ReelNarrator', () {
    late _Maker maker;
    late _Out out;
    late FakeNarrator phone;
    late NaturalVoice v;
    late ReelNarrator n;
    setUp(() async {
      maker = _Maker();
      out = _Out();
      phone = FakeNarrator(voice: false);
      v = voice(server());
      n = ReelNarrator(voice: v, maker: maker, phone: phone, out: out);
    });

    test('without the download the phone reads', () async {
      n.prepare('next', 'en');
      await n.speak('hi', 'en');
      expect(phone.said, [('hi', 'en')]);
      expect(maker.asked, isEmpty);
    });

    test('with it, the natural voice reads both languages', () async {
      await v.download();
      await v.setSpeaker(2);
      expect(await n.speak('hi', 'en'), isTrue);
      expect(await n.speak('مرحبا', 'ar'), isTrue);
      n.prepare('next', 'ar');
      expect(maker.asked, ['hi|en|2|now', 'مرحبا|ar|2|now', 'next|ar|2']);
      expect(out.played, ['hi.wav', 'مرحبا.wav']);
      expect(phone.said, isEmpty);
    });

    test('a scene that could not be made is read by the phone', () async {
      await v.download();
      maker.answer = (_) async => null;
      await n.speak('hi', 'en');
      expect(phone.said, [('hi', 'en')]);
    });

    test('speech finished after a swipe is not played', () async {
      await v.download();
      final slow = Completer<String?>();
      maker.answer = (_) => slow.future;
      final said = n.speak('hi', 'en');
      await n.stop();
      slow.complete('hi.wav');
      expect(await said, isFalse);
      expect(out.played, isEmpty);
      expect(phone.said, isEmpty);
      expect(maker.cleared, 1);
    });

    test('switched off, the phone reads again', () async {
      await v.download();
      await v.setOn(false);
      await n.speak('hi', 'en');
      expect(phone.said, [('hi', 'en')]);
    });
  });

  test('marks and angle brackets are not read', () {
    expect(speechText('Use `List<String>` **now**\n#1'), 'Use List String now 1');
  });
}
