import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../core/book_pictures.dart';
import '../core/figure_match.dart' show captionNumber;
import 'epub_extractor.dart';
import 'figure_finder.dart';
import 'table_finder.dart';

/// A figure taken out of a book: an image file's bytes and its size in pixels.
class CutFigure {
  const CutFigure({required this.image, required this.width, required this.height, required this.caption});
  final Uint8List image;
  final int width, height;
  final String caption;
}

/// The pictures of one type on a page.
List<FoundFigure> findPictures(PictureType type, {required String text, required List<Box> chars, required PagePicture picture}) => switch (type) {
      PictureType.figure => findFigures(text: text, chars: chars, picture: picture),
      PictureType.table => findTables(text: text, chars: chars, picture: picture),
      PictureType.code => findListings(text: text, chars: chars, picture: picture),
    };

/// Takes figures out of book files. Tests use a fake; the app uses [BookFigureCutter].
abstract class FigureCutter {
  /// [picture] as an image, or null when it can't be cut out cleanly. Its unit is a PDF page or an EPUB section.
  Future<CutFigure?> cut(String path, BookPicture picture);

  /// Lets go of the books that were read.
  Future<void> close();
}

/// Widest a figure is kept, in pixels: sharp on a phone, a few hundred KB at most.
const _maxWidth = 1200;

class BookFigureCutter implements FigureCutter {
  /// The feed mixes books, so the last few stay open while figures are looked for.
  final _open = <String, PdfDocument>{};

  @override
  Future<CutFigure?> cut(String path, BookPicture picture) async {
    if (p.extension(path).toLowerCase() != '.epub') return _fromPdf(path, picture);
    // Tables and code are text in an EPUB, not pictures.
    return picture.type == PictureType.figure ? _fromEpub(path, picture.unit, picture.number) : null;
  }

  @override
  Future<void> close() async {
    final docs = [..._open.values];
    _open.clear();
    for (final d in docs) {
      await d.dispose();
    }
  }

  Future<CutFigure?> _fromPdf(String path, BookPicture wanted) async {
    var doc = _open.remove(path);
    if (doc == null) {
      if (Pdfrx.cacheDirectoryPath == null) await pdfrxFlutterInitialize();
      if (_open.length > 2) await _open.remove(_open.keys.first)!.dispose();
      doc = await PdfDocument.openFile(path, useProgressiveLoading: false);
    }
    _open[path] = doc;
    if (wanted.unit < 0 || wanted.unit >= doc.pages.length) return null;
    final page = doc.pages[wanted.unit];
    final raw = await page.loadText();
    if (raw == null) return null;
    final small = await page.render(fullWidth: page.width, fullHeight: page.height, backgroundColor: 0xffffffff);
    if (small == null) return null;
    final text = raw.fullText;
    final chars = [for (final r in raw.charRects) Box(r.left, page.height - r.top, r.right, page.height - r.bottom)];
    final picture = PagePicture(Uint8List.fromList(small.pixels), small.width, small.height, small.width / page.width);
    small.dispose();
    // Going through every pixel takes a moment; the feed keeps scrolling meanwhile.
    final type = wanted.type;
    final found = (await Isolate.run(() => findPictures(type, text: text, chars: chars, picture: picture))).where((f) => f.number == wanted.number).firstOrNull;
    if (found == null) return null;
    final scale = min(3.0, _maxWidth / found.box.width);
    final cut = await page.render(
      x: (found.box.left * scale).round(),
      y: (found.box.top * scale).round(),
      width: (found.box.width * scale).round(),
      height: (found.box.height * scale).round(),
      fullWidth: page.width * scale,
      fullHeight: page.height * scale,
      backgroundColor: 0xffffffff,
    );
    if (cut == null) return null;
    final ui.Image image;
    try {
      final d = ui.ImageDescriptor.raw(await ui.ImmutableBuffer.fromUint8List(cut.pixels), width: cut.width, height: cut.height, pixelFormat: ui.PixelFormat.bgra8888);
      image = (await (await d.instantiateCodec()).getNextFrame()).image;
    } finally {
      cut.dispose();
    }
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = CutFigure(image: png!.buffer.asUint8List(), width: image.width, height: image.height, caption: found.caption);
    image.dispose();
    return out;
  }

  Future<CutFigure?> _fromEpub(String path, int unit, String number) async {
    final found = await Isolate.run(() => epubFigure(epubSection(File(path).readAsBytesSync(), unit), number));
    if (found == null) return null;
    final ui.Image image;
    try {
      image = (await (await ui.instantiateImageCodec(found.image)).getNextFrame()).image;
    } on Object {
      return null; // a vector drawing or a broken file
    }
    final out = CutFigure(image: found.image, width: image.width, height: image.height, caption: found.caption);
    image.dispose();
    return out;
  }
}

/// The picture of [parts] whose caption, right after it or right before it, carries [number].
({Uint8List image, String caption})? epubFigure(List<EpubPart> parts, String number) {
  String? caption(EpubPart? part, {required bool after}) {
    final lines = [for (final l in (part?.text ?? '').split('\n')) if (l.trim().isNotEmpty) l.trim()];
    if (lines.isEmpty) return null;
    final line = after ? lines.first : lines.last;
    return captionNumber(line) == number ? line : null;
  }

  for (final (i, part) in parts.indexed) {
    if (part.image == null) continue;
    final c = caption(parts.elementAtOrNull(i + 1), after: true) ?? (i == 0 ? null : caption(parts[i - 1], after: false));
    if (c != null) return (image: part.image!, caption: c);
  }
  return null;
}
