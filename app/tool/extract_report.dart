// M0 spike (Task 2): how good is the text that comes out of the user's real books?
// Run from app/: flutter test tool/extract_report.dart  -> tool/out/extract-report.md
// Reads the books in place (D:\claude-apps\books); never copies them.
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';

const _books = r'D:\claude-apps\books';
const _pdfs = [
  r'kafka and event driven\confluent-kafka-definitive-guide-complete.pdf',
  r'Designing Data Intensive Applications.pdf',
  r'db\Database Internals.pdf',
];
const _epub = r'Neal Ford - Software architecture - The hard parts.epub';

void main() {
  test('extract report', () async {
    Directory(r'D:\dev\tmp\pdfrx').createSync(recursive: true);
    await pdfrxInitialize(tmpPath: r'D:\dev\tmp\pdfrx');
    final out = StringBuffer('# Extraction report\n\n');
    for (final rel in _pdfs) {
      out.writeln(await _pdfReport('$_books\\$rel'));
    }
    out.writeln(_epubReport('$_books\\$_epub'));
    Directory('tool/out').createSync(recursive: true);
    File('tool/out/extract-report.md').writeAsStringSync(out.toString());
  }, timeout: const Timeout(Duration(minutes: 20)));
}

Future<String> _pdfReport(String path) async {
  final sw = Stopwatch()..start();
  final b = StringBuffer('## ${path.split(r'\').last}\n\n');
  final doc = await PdfDocument.openFile(path);
  final n = doc.pages.length;
  final lengths = <int>[];
  final texts = <int, String>{};
  var lig = 0, soft = 0, hyph = 0, curly = 0;
  for (var i = 0; i < n; i++) {
    final t = (await doc.pages[i].loadText())?.fullText ?? '';
    lengths.add(t.length);
    if (i == 9 || i == 49 || i == 119) texts[i + 1] = t;
    lig += RegExp('[\uFB00-\uFB04]').allMatches(t).length;
    soft += '\u00AD'.allMatches(t).length;
    hyph += RegExp(r'[a-z]-\r?\n[a-z]').allMatches(t).length;
    curly += RegExp('[\u2018\u2019\u201C\u201D]').allMatches(t).length;
  }
  final nonEmpty = lengths.where((l) => l > 0).toList();
  final avg = lengths.isEmpty ? 0 : lengths.reduce((a, c) => a + c) / lengths.length;
  b.writeln('- pages: $n, avg chars/page: ${avg.toStringAsFixed(0)}, '
      'min non-empty: ${nonEmpty.isEmpty ? 0 : nonEmpty.reduce((a, c) => a < c ? a : c)}, '
      'empty pages: ${lengths.where((l) => l == 0).length}');
  b.writeln('- ligatures: $lig, soft hyphens: $soft, "-\\n" breaks: $hyph, curly quotes: $curly');
  b.writeln('- page labels: not exposed by pdfrx 3.0 (no API) -> citations use file page numbers');
  final outline = await doc.loadOutline();
  final flat = <String>[];
  void walk(List<PdfOutlineNode> nodes, int depth) {
    for (final o in nodes) {
      if (flat.length >= 40) return;
      flat.add('${'  ' * depth}- ${o.title} -> p.${o.dest?.pageNumber}');
      walk(o.children, depth + 1);
    }
  }
  walk(outline, 0);
  b.writeln('- outline top-level entries: ${outline.length}\n\n### Outline (first 40)\n\n${flat.join('\n')}\n');
  for (final e in texts.entries) {
    b.writeln('### Page ${e.key} text\n\n```\n${e.value}\n```\n');
  }
  b.writeln('- extraction time: ${sw.elapsed.inSeconds}s\n');
  await doc.dispose();
  return b.toString();
}

String _epubReport(String path) {
  final b = StringBuffer('## ${path.split(r'\').last}\n\n');
  final arc = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
  String read(String name) => String.fromCharCodes(arc.findFile(name)!.content);
  final container = read('META-INF/container.xml');
  final opfPath = RegExp(r'full-path="([^"]+)"').firstMatch(container)!.group(1)!;
  final opf = read(opfPath);
  final base = opfPath.contains('/') ? opfPath.substring(0, opfPath.lastIndexOf('/') + 1) : '';
  final spine = RegExp(r'<itemref[^>]*idref="([^"]+)"').allMatches(opf).map((m) => m.group(1)!).toList();
  final hrefs = {
    for (final m in RegExp(r'<item\b[^>]*>').allMatches(opf))
      if (RegExp(r'id="([^"]+)"').firstMatch(m.group(0)!) case final id?)
        id.group(1)!: RegExp(r'href="([^"]+)"').firstMatch(m.group(0)!)?.group(1) ?? '',
  };
  b.writeln('- OPF: $opfPath, spine items: ${spine.length}');
  final hasNav = opf.contains('properties="nav"'), hasNcx = opf.contains('application/x-dtbncx+xml');
  b.writeln('- nav.xhtml: $hasNav, toc.ncx: $hasNcx');
  var shown = 0;
  for (final id in spine) {
    final file = arc.findFile('$base${hrefs[id]}');
    if (file == null) continue;
    final html = String.fromCharCodes(file.content);
    final heads = RegExp(r'<h([1-3])[^>]*>(.*?)</h\1>', dotAll: true).allMatches(html)
        .map((m) => 'h${m.group(1)}: ${m.group(2)!.replaceAll(RegExp(r'<[^>]+>'), '').trim()}').toList();
    final text = html.replaceAll(RegExp(r'<[^>]+>'), ' ').replaceAll(RegExp(r'\s+'), ' ');
    b.writeln('- ${hrefs[id]}: ${text.length} chars, ${heads.length} headings, '
        'pre blocks: ${'<pre'.allMatches(html).length}${heads.isEmpty ? '' : ' — first: ${heads.take(4).join(' | ')}'}');
    if (++shown >= 12) break;
  }
  return b.toString();
}
