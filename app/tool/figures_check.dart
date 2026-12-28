// How well are the figures of the user's real books found? Run from app/:
//   flutter test tool/figures_check.dart --dart-define=TYPE=table --dart-define=PART=0 --dart-define=PARTS=3
// Reads D:\claude-apps\books in place; writes one sheet per book to tool/out/figures (git-ignored).
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/book_pictures.dart';
import 'package:intbook/import/figure_cutter.dart' show findPictures;
import 'package:intbook/import/page_ink.dart';
import 'package:pdfrx/pdfrx.dart';

const _part = int.fromEnvironment('PART'), _parts = int.fromEnvironment('PARTS', defaultValue: 1);
const _sample = int.fromEnvironment('SAMPLE', defaultValue: 12);
const _book = String.fromEnvironment('BOOK');

/// figure, table or code.
const _type = String.fromEnvironment('TYPE', defaultValue: 'figure');

Future<ui.Image> _image(Uint8List bgra, int w, int h) async {
  final b = await ui.ImmutableBuffer.fromUint8List(bgra);
  final d = ui.ImageDescriptor.raw(b, width: w, height: h, pixelFormat: ui.PixelFormat.bgra8888);
  return (await (await d.instantiateCodec()).getNextFrame()).image;
}

void main() {
  final type = PictureType.values.byName(_type);
  test('figures', () async {
    Directory('D:/dev/tmp/pdfrx').createSync(recursive: true);
    Directory('tool/out/figures').createSync(recursive: true);
    await pdfrxInitialize(tmpPath: 'D:/dev/tmp/pdfrx');
    final seen = <int>{};
    final files = [
      for (final f in Directory('D:/claude-apps/books').listSync(recursive: true).whereType<File>())
        if (f.path.toLowerCase().endsWith('.pdf') && seen.add(f.lengthSync())) f
    ]..sort((a, b) => a.path.compareTo(b.path));
    for (final (n, f) in files.indexed) {
      if (n % _parts != _part || !f.path.contains(_book)) continue;
      final name = f.uri.pathSegments.last;
      final sw = Stopwatch()..start();
      try {
        final doc = await PdfDocument.openFile(f.path, useProgressiveLoading: false);
        final pages = <int>[];
        // Pages spread over the book until enough have a caption.
        final step = type == PictureType.figure ? max(1, doc.pages.length ~/ 160) : 1; // tables and code are rare
        for (var i = 0; i < doc.pages.length; i += step) {
          final t = (await doc.pages[i].loadText())?.fullText ?? '';
          if (t.split(RegExp(r'[\r\n]+')).any((l) => captionOf(l)?.type == type)) pages.add(i);
        }
        final textMs = sw.elapsedMilliseconds;
        final every = max(1, pages.length ~/ _sample);
        final picked = [for (var i = 0; i < pages.length; i += every) pages[i]].take(_sample).toList();
        var captions = 0, found = 0;
        final missed = <int>[];
        final shots = <ui.Image>[];
        for (final i in picked) {
          final page = doc.pages[i];
          final raw = (await page.loadText())!;
          final chars = [for (final r in raw.charRects) Box(r.left, page.height - r.top, r.right, page.height - r.bottom)];
          final small = (await page.render(fullWidth: page.width, fullHeight: page.height, backgroundColor: 0xffffffff))!;
          final figures = findPictures(type, text: raw.fullText, chars: chars, picture: PagePicture(small.pixels, small.width, small.height, small.width / page.width));
          small.dispose();
          captions += linesOf(raw.fullText, chars).where((l) => captionOf(l.text)?.type == type).length;
          found += figures.length;
          if (figures.isEmpty) missed.add(i + 1);
          for (final g in figures.take(1)) {
            const s = 1.0;
            final h = g.box.height;
            final shot = (await page.render(x: (g.box.left * s).round(), y: (g.box.top * s).round(), width: (g.box.width * s).round(), height: (h * s).round(), fullWidth: page.width * s, fullHeight: page.height * s, backgroundColor: 0xffffffff))!;
            shots.add(await _image(Uint8List.fromList(shot.pixels), shot.width, shot.height));
            shot.dispose();
          }
        }
        // ignore: avoid_print
        print('RESULT ${name.length > 48 ? name.substring(0, 48) : name} | pages ${doc.pages.length} | with captions ${pages.length} of ${(doc.pages.length / step).ceil()} read | tried ${picked.length} pages: captions $captions, found $found, nothing on $missed | text $textMs ms, all ${sw.elapsedMilliseconds} ms');
        if (shots.isNotEmpty) {
          const cw = 330.0, ch = 260.0, cols = 4;
          final rows = (shots.length / cols).ceil();
          final rec = ui.PictureRecorder();
          final c = ui.Canvas(rec)..drawColor(const ui.Color(0xff6688aa), ui.BlendMode.src);
          for (final (k, im) in shots.indexed) {
            final z = min((cw - 10) / im.width, (ch - 10) / im.height);
            c.drawImageRect(im, ui.Rect.fromLTWH(0, 0, im.width * 1.0, im.height * 1.0), ui.Rect.fromLTWH(k % cols * cw + 5, k ~/ cols * ch + 5, im.width * z, im.height * z), ui.Paint()..filterQuality = ui.FilterQuality.medium);
          }
          final sheet = await rec.endRecording().toImage((cw * cols).round(), (ch * rows).round());
          final png = await sheet.toByteData(format: ui.ImageByteFormat.png);
          File('tool/out/figures/${type == PictureType.figure ? '' : '$_type-'}${n.toString().padLeft(2, '0')}.png').writeAsBytesSync(png!.buffer.asUint8List());
        }
        await doc.dispose();
      } on Object catch (e) {
        // ignore: avoid_print
        print('RESULT $name FAILED ${e.runtimeType} $e');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
