// M0 spike (Task 3): does the Gemini free tier work the way the design assumes?
// The user runs it themselves so the key never enters a file or a transcript:
//   ! INTBOOK_GEMINI_KEY=<key> flutter test tool/gemini_live_check.dart
// Writes tool/out/gemini-check.md. Never prints the key.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:pdfrx/pdfrx.dart';

const _base = 'https://generativelanguage.googleapis.com/v1beta';
const _ddia = r'D:\claude-apps\books\Designing Data Intensive Applications.pdf';

void main() {
  final key = Platform.environment['INTBOOK_GEMINI_KEY'];
  test('gemini live check', () async {
    if (key == null || key.isEmpty) {
      // ignore: avoid_print
      print('skipped: no key (set INTBOOK_GEMINI_KEY)');
      return;
    }
    final out = StringBuffer('# Gemini free-tier check\n\n');
    final headers = {'x-goog-api-key': key, 'content-type': 'application/json'};

    final models = await http.get(Uri.parse('$_base/models?pageSize=200'), headers: headers);
    out.writeln('## GET /models -> ${models.statusCode}\n');
    if (models.statusCode == 200) {
      final names = ((jsonDecode(models.body) as Map)['models'] as List)
          .map((m) => (m as Map)['name'] as String)
          .where((n) => n.contains('flash'))
          .toList();
      out.writeln(names.map((n) => '- $n').join('\n'));
    }

    final cfg = jsonDecode(File('../engine/models.json').readAsStringSync())['gemini'] as Map;
    final schema = jsonDecode(File('../engine/schemas/map_chapter.json').readAsStringSync());
    final sample = await _ddiaReplicationText();
    for (final model in [cfg['cheap'], cfg['writer']]) {
      final body = {
        'systemInstruction': {
          'parts': [
            {'text': 'List the concepts a developer must learn from these numbered units of a technical book. '
                'Use only the text. Output JSON only.'}
          ]
        },
        'contents': [
          {'role': 'user', 'parts': [{'text': sample}]}
        ],
        'generationConfig': {'responseMimeType': 'application/json', 'responseJsonSchema': schema},
      };
      final sw = Stopwatch()..start();
      final r = await http.post(Uri.parse('$_base/models/$model:generateContent'),
          headers: headers, body: jsonEncode(body));
      out.writeln('\n## $model -> ${r.statusCode} in ${sw.elapsedMilliseconds} ms\n');
      out.writeln('Headers: ${r.headers.keys.where((h) => !h.contains('cookie')).join(', ')}\n');
      out.writeln('```json\n${r.body.replaceAll(key, '<key>')}\n```');
    }
    Directory('tool/out').createSync(recursive: true);
    File('tool/out/gemini-check.md').writeAsStringSync(out.toString());
    // ignore: avoid_print
    print('wrote tool/out/gemini-check.md');
  }, timeout: const Timeout(Duration(minutes: 5)));
}

/// ~2,000 characters from the start of DDIA chapter 5 (Replication), as numbered units.
Future<String> _ddiaReplicationText() async {
  Directory(r'D:\dev\tmp\pdfrx').createSync(recursive: true);
  await pdfrxInitialize(tmpPath: r'D:\dev\tmp\pdfrx');
  final doc = await PdfDocument.openFile(_ddia);
  int? start;
  void walk(List<PdfOutlineNode> nodes) {
    for (final n in nodes) {
      if (start == null && n.title.contains('5. Replication')) start = n.dest?.pageNumber;
      walk(n.children);
    }
  }
  walk(await doc.loadOutline());
  final first = (start ?? 170) - 1;
  final b = StringBuffer();
  for (var i = first; i < first + 2 && i < doc.pages.length; i++) {
    final t = (await doc.pages[i].loadText())?.fullText ?? '';
    b.writeln('<<unit $i | p. ${i + 1}>>\n$t');
  }
  await doc.dispose();
  final s = b.toString();
  return s.length > 2000 ? s.substring(0, 2000) : s;
}
