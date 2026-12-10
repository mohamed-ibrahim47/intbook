import 'package:pdfrx/pdfrx.dart';

import 'pdf_extractor.dart' show printedPageNumber;

/// What the extractor needs from a PDF. Tests use a fake; the app uses [PdfrxSource].
abstract class PdfSource {
  int get pageCount;
  Future<String> pageText(int index);

  /// The page number printed in the book ("97", "xii"), or null when unknown.
  Future<String?> pageLabel(int index);
  Future<List<OutlineEntry>> outline();
  Future<String?> title();
}

class OutlineEntry {
  const OutlineEntry({required this.title, required this.pageIndex, required this.depth});

  final String title;

  /// 0-based; -1 when the entry has no destination.
  final int pageIndex;
  final int depth;

  @override
  String toString() => 'OutlineEntry($title @$pageIndex d$depth)';
}

/// PDFium-backed source. Call `pdfrxFlutterInitialize()` (app) or `pdfrxInitialize()` (tests/tools) first.
class PdfrxSource implements PdfSource {
  PdfrxSource._(this._doc);

  final PdfDocument _doc;
  final _texts = <int, String>{};

  static Future<PdfrxSource> open(String path) async => PdfrxSource._(await PdfDocument.openFile(path));

  Future<void> close() => _doc.dispose();

  @override
  int get pageCount => _doc.pages.length;

  @override
  Future<String> pageText(int index) async =>
      _texts[index] ??= (await _doc.pages[index].loadText())?.fullText ?? '';

  /// pdfrx exposes no page labels, so the number is read from the running footer/header.
  @override
  Future<String?> pageLabel(int index) async => printedPageNumber(await pageText(index));

  @override
  Future<List<OutlineEntry>> outline() async {
    final out = <OutlineEntry>[];
    void walk(List<PdfOutlineNode> nodes, int depth) {
      for (final n in nodes) {
        final page = n.dest?.pageNumber ?? 0;
        out.add(OutlineEntry(title: n.title.trim(), pageIndex: page - 1, depth: depth));
        walk(n.children, depth + 1);
      }
    }

    walk(await _doc.loadOutline(), 0);
    return out;
  }

  @override
  Future<String?> title() async => null;
}
