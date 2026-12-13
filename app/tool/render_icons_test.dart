// Renders the launcher icons from the app's own logo painter (lib/ui/logo.dart), so the icon and
// the in-app logo never drift apart. Run in app/:  flutter test tool/render_icons_test.dart
// It writes into android/app/src/main/res/ and ../docs/icon-512.png; commit the results.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/ui/logo.dart';

const res = 'android/app/src/main/res';
const densities = {'mdpi': 1.0, 'hdpi': 1.5, 'xhdpi': 2.0, 'xxhdpi': 3.0, 'xxxhdpi': 4.0};

/// [px] square PNG. The logo (a 120-unit box) is drawn [fraction] of the size, centred.
Future<void> render(String path, int px, {required bool background, double fraction = 1}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final side = px * fraction, inset = (px - side) / 2;
  canvas.translate(inset, inset);
  LogoPainter(background: background).paint(canvas, Size.square(side));
  final image = await recorder.endRecording().toImage(px, px);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(png!.buffer.asUint8List());
}

void main() {
  test('render launcher icons', () async {
    for (final e in densities.entries) {
      // Legacy icon (Android 7 and older): the whole logo, black rounded square included.
      await render('$res/mipmap-${e.key}/ic_launcher.png', (48 * e.value).round(), background: true);
      // Adaptive foreground: white letters only, kept well inside the 66 dp safe circle of 108 dp.
      await render('$res/drawable-${e.key}/ic_launcher_foreground.png', (108 * e.value).round(), background: false, fraction: 0.62);
    }
    await render('../docs/icon-512.png', 512, background: true);
    File('$res/mipmap-anydpi-v26/ic_launcher.xml')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_foreground" />
</adaptive-icon>
''');
    File('$res/values/ic_launcher_background.xml').writeAsStringSync('''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#FF000000</color>
</resources>
''');
  });
}
