// M2 end-to-end check: real book -> extractor -> SQLite -> Gemini map pass -> ordering.
// The user runs it with their own key (never committed, never printed):
//   ! cd app && INTBOOK_GEMINI_KEY=<key> flutter test tool/map_live_check.dart
// Writes tool/out/map-report.md (git-ignored). Without a key it prints "skipped" and passes.
// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/ordering.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/gemini_provider.dart';
import 'package:intbook/engine/map_builder.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:intbook/engine/provider.dart';
import 'package:intbook/engine/quota.dart';
import 'package:intbook/import/pdf_extractor.dart';
import 'package:intbook/import/pdf_source.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _book = r'D:\claude-apps\books\Designing Data Intensive Applications.pdf';
const _dbPath = r'D:\dev\tmp\intbook\map-live-check.db';
const _chaptersToMap = 3;

/// Counts what the run spends, per model.
class _Counting implements AiProvider {
  _Counting(this.inner);
  final AiProvider inner;
  final perModel = <String, ({int requests, int input, int output})>{};

  @override
  String get id => inner.id;

  @override
  Future<AiResponse> complete(AiRequest r) async {
    final res = await inner.complete(r);
    final p = perModel[res.model] ?? (requests: 0, input: 0, output: 0);
    perModel[res.model] = (requests: p.requests + 1, input: p.input + res.inputTokens, output: p.output + res.outputTokens);
    return res;
  }

  @override
  Future<bool> validateKey() => inner.validateKey();
}

void main() {
  test('map live check', () async {
    final key = Platform.environment['INTBOOK_GEMINI_KEY'];
    if (key == null || key.isEmpty) {
      print('skipped: no key (set INTBOOK_GEMINI_KEY)');
      return;
    }

    Directory(r'D:\dev\tmp\pdfrx').createSync(recursive: true);
    Directory(r'D:\dev\tmp\intbook').createSync(recursive: true);
    if (File(_dbPath).existsSync()) File(_dbPath).deleteSync();
    await pdfrxInitialize(tmpPath: r'D:\dev\tmp\pdfrx');
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

    final src = await PdfrxSource.open(_book);
    final book = await extractPdf(src, bookId: 'ddia', fallbackTitle: 'DDIA');
    await src.close();

    final repo = Repository(await openIntbookDb(_dbPath));
    await repo.saveBook(book, filePath: _book);

    // Map only the first few real chapters: mark front matter and everything after them as done.
    final wanted = book.chapters.where((c) => c.title != 'Front matter').take(_chaptersToMap).map((c) => c.index).toList();
    await repo.db.update('chapters', {'mapped': 1},
        where: 'book_id = ? AND idx NOT IN (${wanted.join(',')})', whereArgs: ['ddia']);

    final cfg = jsonDecode(File('../engine/models.json').readAsStringSync())['gemini'] as Map;
    final daily = (cfg['dailyRequests'] as Map).map((k, v) => MapEntry(k as String, v as int));
    final quota = QuotaPlanner(repo, provider: 'gemini', dailyRequests: daily);
    final provider = _Counting(GeminiProvider(
      apiKey: key,
      models: {ModelTier.cheap: cfg['cheap'] as String, ModelTier.writer: cfg['writer'] as String},
      quota: quota,
    ));
    final prompts = Prompts.fromStrings(
      {mapTask: File('../engine/prompts/$mapTask.md').readAsStringSync()},
      {mapTask: (jsonDecode(File('../engine/schemas/$mapTask.json').readAsStringSync()) as Map).cast<String, Object?>()},
    );

    final out = StringBuffer('# Map live check: ${book.title}\n\n');
    final started = DateTime.now();
    MapProgress progress;
    try {
      progress = await MapBuilder(provider: provider, prompts: prompts, repo: repo).buildAll('ddia');
    } on ProviderError catch (e) {
      out.writeln('**Stopped with an error:** ${e.toString().replaceAll(key, '<key>')}\n');
      progress = MapProgress(bookId: 'ddia', mappedChapters: -1, totalChapters: book.chapters.length);
    }
    final took = DateTime.now().difference(started);
    out.writeln('Chapters mapped: ${wanted.length} requested; '
        '${progress.waitingUntil == null ? 'finished' : 'paused by quota until ${progress.waitingUntil}'} in ${took.inSeconds}s.\n');

    final map = await repo.loadMap();
    String labels(List<int> units) => units.map((u) => book.units[u].label).join(', ');
    for (final idx in wanted) {
      final ch = book.chapters[idx];
      final cs = map.concepts.values.where((c) => c.firstUnit >= ch.firstUnit && c.firstUnit <= ch.lastUnit).toList()
        ..sort((a, b) => a.firstUnit.compareTo(b.firstUnit));
      out.writeln('## ${ch.title} (${book.units[ch.firstUnit].label} – ${book.units[ch.lastUnit].label}): ${cs.length} concepts\n');
      for (final c in cs) {
        final pre = map.prereqsOf(c.id).map((p) => map.concepts[p]!.name).join(', ');
        out.writeln('- **${c.name}** — ${c.summary}');
        out.writeln('  - pages: ${labels(c.units)}${pre.isEmpty ? '' : '\n  - needs: $pre'}');
      }
      out.writeln();
    }

    out.writeln('## Feed order: first 15 of nextConcepts\n');
    var i = 1;
    for (final c in nextConcepts(map, {}, count: 15)) {
      out.writeln('${i++}. ${c.name} (${book.units[c.firstUnit].label})');
    }

    out.writeln('\n## Spend\n');
    out.writeln('| Model | Requests | Input tokens | Output tokens |\n|---|---|---|---|');
    for (final e in provider.perModel.entries) {
      out.writeln('| ${e.key} | ${e.value.requests} | ${e.value.input} | ${e.value.output} |');
    }

    await repo.db.close();
    Directory('tool/out').createSync(recursive: true);
    File('tool/out/map-report.md').writeAsStringSync(out.toString().replaceAll(key, '<key>'));
    print('wrote tool/out/map-report.md');
  }, timeout: const Timeout(Duration(minutes: 15)));
}
