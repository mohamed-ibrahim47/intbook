import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

/// Width and height from a PNG's IHDR chunk.
(int, int) pngSize(String path) {
  final b = ByteData.sublistView(File(path).readAsBytesSync());
  return (b.getUint32(16), b.getUint32(20));
}

const res = 'android/app/src/main/res';
const densities = {'mdpi': 1.0, 'hdpi': 1.5, 'xhdpi': 2.0, 'xxhdpi': 3.0, 'xxxhdpi': 4.0};

void main() {
  test('every density has the launcher icon (48 dp) and the adaptive foreground (108 dp) at its size', () {
    for (final e in densities.entries) {
      final legacy = (48 * e.value).round(), fg = (108 * e.value).round();
      expect(pngSize('$res/mipmap-${e.key}/ic_launcher.png'), (legacy, legacy), reason: e.key);
      expect(pngSize('$res/drawable-${e.key}/ic_launcher_foreground.png'), (fg, fg), reason: e.key);
    }
  });

  test('Android 8+ uses the adaptive icon on a black background', () {
    final xml = File('$res/mipmap-anydpi-v26/ic_launcher.xml').readAsStringSync();
    expect(xml, contains('@color/ic_launcher_background'));
    expect(xml, contains('@drawable/ic_launcher_foreground'));
    expect(File('$res/values/ic_launcher_background.xml').readAsStringSync(), contains('#FF000000'));
  });

  test('a 512 px icon for the README and store', () => expect(pngSize('../docs/icon-512.png'), (512, 512)));

  testWidgets('the adaptive foreground is white letters on transparent, inside the 66 dp safe circle', (t) async {
    await t.runAsync(() async {
      final codec = await ui.instantiateImageCodec(File('$res/drawable-xxxhdpi/ic_launcher_foreground.png').readAsBytesSync());
      final img = (await codec.getNextFrame()).image;
      final px = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      final w = img.width;
      int alpha(int x, int y) => px.getUint8((y * w + x) * 4 + 3);
      expect(alpha(2, 2), 0);
      var minX = w, maxX = 0, minY = w, maxY = 0, opaque = 0;
      for (var y = 0; y < w; y++) {
        for (var x = 0; x < w; x++) {
          if (alpha(x, y) > 128) {
            opaque++;
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
          }
        }
      }
      expect(opaque, greaterThan(w * w ~/ 10)); // the letters are there
      // Every corner of the letters' box lies inside the safe circle (radius 33/108 of the side).
      final r = w * 33 / 108, c = w / 2;
      for (final (x, y) in [(minX, minY), (maxX, minY), (minX, maxY), (maxX, maxY)]) {
        expect((x - c) * (x - c) + (y - c) * (y - c), lessThan(r * r), reason: '($x, $y)');
      }
    });
  });
}
