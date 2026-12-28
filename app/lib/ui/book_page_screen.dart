import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../app/app_state.dart';
import '../core/quote_check.dart';
import '../import/epub_extractor.dart';
import 'app_scope.dart';
import 'feed_screen.dart' show EmptyMessage;

/// Opens the book where [item] comes from, with the sentences it rests on marked. [unit]: another page than its
/// picture's, or the first one it quotes.
void openBookPage(BuildContext context, FeedItem item, {int? unit}) {
  unit ??= item.post.picture?.unit;
  final quotes = <int, List<String>>{};
  for (final c in item.post.citations) {
    (quotes[c.unit] ??= []).add(c.quote);
  }
  if (unit == null && quotes.isEmpty) return;
  Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => BookPageScreen(bookId: item.post.bookId, title: item.bookTitle, unit: unit ?? quotes.keys.reduce(min), quotes: quotes)));
}

/// Shows a PDF from page [unit] on. Replaced in tests, which have no PDF engine.
typedef PdfView = Widget Function(String path, int unit, Map<int, List<String>> quotes, ValueChanged<int> onPage);
Widget defaultPdfView(String path, int unit, Map<int, List<String>> quotes, ValueChanged<int> onPage) =>
    _PdfPages(path: path, unit: unit, quotes: quotes, onPage: onPage);
PdfView pdfView = defaultPdfView;

/// Reads an EPUB section away from the screen's own thread. Replaced in tests.
Future<List<EpubPart>> defaultReadSection(String path, int unit) => Isolate.run(() => epubSection(File(path).readAsBytesSync(), unit));
Future<List<EpubPart>> Function(String path, int unit) readSection = defaultReadSection;

/// The reader's own book at one page: the real page of a PDF, or the section of an EPUB with its pictures.
class BookPageScreen extends StatefulWidget {
  const BookPageScreen({super.key, required this.bookId, required this.title, required this.unit, this.quotes = const {}});
  final String bookId, title;
  final int unit;

  /// Marked sentences by page.
  final Map<int, List<String>> quotes;

  @override
  State<BookPageScreen> createState() => _BookPageScreenState();
}

class _BookPageScreenState extends State<BookPageScreen> {
  AppState? _state;
  String? _path;
  bool _looked = false;
  String _page = '';
  int _shown = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_state != null) return;
    _state = AppScope.of(context);
    _load();
  }

  Future<void> _load() async {
    _onPage(widget.unit);
    final path = await _state!.bookFile(widget.bookId);
    if (mounted) {
      setState(() {
        _path = path;
        _looked = true;
      });
    }
  }

  Future<void> _onPage(int unit) async {
    if (unit == _shown) return;
    _shown = unit;
    final name = await _state!.pageName(widget.bookId, unit);
    if (mounted && unit == _shown) setState(() => _page = name);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final path = _path;
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w800)),
          if (_page.isNotEmpty)
            Text(_page, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ]),
      ),
      body: !_looked
          ? const SizedBox()
          : path == null
              ? const EmptyMessage(icon: Icons.menu_book_outlined, title: 'The book is not here', text: "This book's file is no longer on the phone, so its pages can't be opened.")
              : path.toLowerCase().endsWith('.epub')
                  ? _Section(path: path, unit: widget.unit, quotes: widget.quotes[widget.unit] ?? const [])
                  : pdfView(path, widget.unit, widget.quotes, _onPage),
    );
  }
}

/// Like a marker pen on paper.
const _mark = Color(0xFFFFE27A);

class _PdfPages extends StatefulWidget {
  const _PdfPages({required this.path, required this.unit, required this.quotes, required this.onPage});
  final String path;
  final int unit;
  final Map<int, List<String>> quotes;
  final ValueChanged<int> onPage;

  @override
  State<_PdfPages> createState() => _PdfPagesState();
}

class _PdfPagesState extends State<_PdfPages> {
  final _marks = <int, List<PdfRect>>{};

  Future<void> _findQuotes(PdfDocument doc, PdfViewerController controller) async {
    for (final e in widget.quotes.entries) {
      if (e.key < 0 || e.key >= doc.pages.length) continue;
      final text = await doc.pages[e.key].loadText();
      if (!mounted) return;
      if (text == null) continue;
      _marks[e.key] = [
        for (final q in e.value)
          if (locateQuote(text.fullText, q) case final at?) ...markedLines(text.charRects.sublist(at.start, min(at.end, text.charRects.length)))
      ];
    }
    if (mounted && controller.isReady) controller.invalidate();
  }

  void _paint(Canvas canvas, Rect pageRect, PdfPage page) {
    final pen = Paint()
      ..color = _mark
      ..blendMode = BlendMode.multiply;
    for (final r in _marks[page.pageNumber - 1] ?? const <PdfRect>[]) {
      canvas.drawRect(r.toRect(page: page, scaledPageSize: pageRect.size).shift(pageRect.topLeft).inflate(pageRect.width / 400), pen);
    }
  }

  @override
  Widget build(BuildContext context) => PdfViewer.file(
        widget.path,
        // All page sizes first, or the start page is guessed wrong.
        useProgressiveLoading: false,
        initialPageNumber: widget.unit + 1,
        params: PdfViewerParams(
          backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
          pagePaintCallbacks: [_paint],
          onViewerReady: _findQuotes,
          onPageChanged: (n) {
            if (n != null) widget.onPage(n - 1);
          },
          errorBannerBuilder: (_, _, _, _) =>
              const EmptyMessage(icon: Icons.menu_book_outlined, title: "The page didn't open", text: "This book's file could not be read."),
        ),
      );
}

/// One box per line for a run of characters.
List<PdfRect> markedLines(List<PdfRect> chars) {
  final out = <PdfRect>[];
  for (final c in chars) {
    if (c.right <= c.left || c.top <= c.bottom) continue;
    final last = out.lastOrNull;
    final middle = (c.top + c.bottom) / 2;
    if (last != null && middle < last.top && middle > last.bottom && c.right > last.left) {
      out.last = PdfRect(min(last.left, c.left), max(last.top, c.top), max(last.right, c.right), min(last.bottom, c.bottom));
    } else {
      out.add(c);
    }
  }
  return out;
}

class _Section extends StatefulWidget {
  const _Section({required this.path, required this.unit, required this.quotes});
  final String path;
  final int unit;
  final List<String> quotes;

  @override
  State<_Section> createState() => _SectionState();
}

class _SectionState extends State<_Section> {
  late final _parts = readSection(widget.path, widget.unit);

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _parts,
        builder: (context, s) {
          if (s.hasError || (s.data?.isEmpty ?? false)) {
            return const EmptyMessage(icon: Icons.menu_book_outlined, title: "The page didn't open", text: "This book's file could not be read.");
          }
          return ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 40), children: [
            for (final part in s.data ?? const <EpubPart>[])
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: part.image == null
                    ? _text(context, part.text)
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: ColoredBox(color: Colors.white, child: Image.memory(part.image!, errorBuilder: (_, _, _) => const SizedBox())),
                      ),
              )
          ]);
        },
      );

  Widget _text(BuildContext context, String text) {
    final spots = [for (final q in widget.quotes) ?locateQuote(text, q)]..sort((a, b) => a.start.compareTo(b.start));
    final spans = <TextSpan>[];
    var at = 0;
    for (final q in spots) {
      if (q.start < at) continue;
      spans
        ..add(TextSpan(text: text.substring(at, q.start)))
        ..add(TextSpan(text: text.substring(q.start, q.end), style: const TextStyle(backgroundColor: _mark, color: Colors.black)));
      at = q.end;
    }
    return Text.rich(TextSpan(children: [...spans, TextSpan(text: text.substring(at))]), style: Theme.of(context).textTheme.bodyLarge!.copyWith(height: 1.5));
  }
}
