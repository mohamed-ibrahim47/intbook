// Spike helper: run the real extractor on the user's books and print chapters + labels.
// Run from app/: flutter test tool/chapters_check.dart -> tool/out/chapters-check.md
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/import/pdf_extractor.dart';
import 'package:intbook/import/pdf_source.dart';
import 'package:pdfrx/pdfrx.dart';

const _pdfs = {
  'kafka': r'D:\claude-apps\books\kafka and event driven\confluent-kafka-definitive-guide-complete.pdf',
  'ddia': r'D:\claude-apps\books\Designing Data Intensive Applications.pdf',
  'dbi': r'D:\claude-apps\books\db\Database Internals.pdf',
};

void main() {
  test('chapters check', () async {
    Directory(r'D:\dev\tmp\pdfrx').createSync(recursive: true);
    await pdfrxInitialize(tmpPath: r'D:\dev\tmp\pdfrx');
    final out = StringBuffer('# Chapters check\n');
    for (final e in _pdfs.entries) {
      final src = await PdfrxSource.open(e.value);
      final b = await extractPdf(src, bookId: e.key, fallbackTitle: e.key);
      out.writeln('\n## ${e.key}: ${b.units.length} units, ${b.chapters.length} chapters\n');
      for (final c in b.chapters) {
        out.writeln('- ${c.title} (${b.units[c.firstUnit].label} – ${b.units[c.lastUnit].label}, ${c.lastUnit - c.firstUnit + 1} units)');
      }
      final labelled = b.units.where((u) => !RegExp(r'^p\. \d+$').hasMatch(u.label) || u.label != 'p. ${u.index + 1}').length;
      out.writeln('\nunits with a printed label different from the file page: $labelled / ${b.units.length}');
      await src.close();
    }
    Directory('tool/out').createSync(recursive: true);
    File('tool/out/chapters-check.md').writeAsStringSync(out.toString());
  }, timeout: const Timeout(Duration(minutes: 10)));
}
