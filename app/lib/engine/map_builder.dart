import 'dart:convert';

import '../core/normalize.dart';
import '../core/text_unit.dart';
import '../data/repository.dart';
import 'prompts.dart';
import 'provider.dart';

const mapTask = 'map_chapter';

/// Largest user message for one map request, in characters (about 15k tokens).
const maxPartChars = 60000;

/// A chapter whose answer is refused or invalid on this many runs is skipped, so one bad chapter
/// can't hold the whole book in "mapping" (posts wait for the map). Transient errors never count.
const maxChapterFailures = 3;

/// Chapters that teach nothing and would only add noise (an index lists every term): never sent.
final _notContent = RegExp(
    r'^(front matter|index|about the authors?|colophon|(table of )?contents|copyright|acknowledge?ments|dedication)$',
    caseSensitive: false);

class MapProgress {
  const MapProgress({required this.bookId, required this.mappedChapters, required this.totalChapters, this.waitingUntil});

  final String bookId;
  final int mappedChapters;
  final int totalChapters;

  /// Set when the daily quota ran out: mapping resumes after this time.
  final DateTime? waitingUntil;

  bool get done => mappedChapters >= totalChapters;
}

/// The map pass (design §5.3): one cheap-model request per chapter (or per ≤60k-char part of a
/// long chapter), resumable chapter by chapter, so a quota stop loses at most the chapter in flight.
class MapBuilder {
  MapBuilder({required this.provider, required this.prompts, required this.repo});

  final AiProvider provider;
  final Prompts prompts;
  final Repository repo;

  /// Maps the first unmapped chapter. Returns with [MapProgress.waitingUntil] set if the quota ran out.
  Future<MapProgress> buildNext(String bookId) async {
    final chapter = await repo.firstUnmappedChapter(bookId);
    if (chapter == null) {
      await repo.setBookStatus(bookId, 'ready');
      return _progress(bookId);
    }
    await repo.setBookStatus(bookId, 'mapping');
    final ch = (await repo.chapters(bookId)).firstWhere((c) => c.index == chapter);
    if (_notContent.hasMatch(ch.title.trim())) {
      await repo.skipChapter(bookId, chapter);
      return _finish(bookId);
    }
    final units = await repo.units(bookId, from: ch.firstUnit, to: ch.lastUnit);

    final merged = <String, _Merged>{};
    try {
      for (final part in splitParts(units)) {
        for (final c in await _mapPart(part, ch)) {
          final key = conceptKey(c.name);
          if (key.isEmpty) continue;
          (merged[key] ??= _Merged(c.name, c.summary)).add(c);
        }
      }
    } on QuotaExhausted catch (e) {
      return _progress(bookId, waitingUntil: e.resetsAt);
    } on ProviderError catch (e) {
      if (e.transient || e.account) rethrow; // not the chapter's fault
      if (await repo.recordChapterFailure(bookId, chapter) < maxChapterFailures) rethrow;
      await repo.skipChapter(bookId, chapter);
      return _finish(bookId);
    }

    await repo.saveChapterConcepts(bookId, chapter, [for (final m in merged.values) m.toRaw()]);
    return _finish(bookId);
  }

  Future<MapProgress> _finish(String bookId) async {
    if (await repo.firstUnmappedChapter(bookId) == null) await repo.setBookStatus(bookId, 'ready');
    return _progress(bookId);
  }

  /// Maps chapters until the book is done or the quota runs out.
  Future<MapProgress> buildAll(String bookId) async {
    while (true) {
      final p = await buildNext(bookId);
      if (p.done || p.waitingUntil != null) return p;
    }
  }

  Future<List<RawConcept>> _mapPart(List<TextUnit> part, Chapter ch) async {
    final request = AiRequest(
      task: mapTask,
      system: prompts.system(mapTask),
      user: _userMessage(part),
      schema: prompts.schema(mapTask),
      tier: ModelTier.cheap,
    );
    FormatException? last;
    for (var attempt = 0; attempt < 2; attempt++) {
      final res = await provider.complete(request);
      try {
        return _parse(res.json, ch);
      } on FormatException catch (e) {
        last = e;
      }
    }
    throw ProviderError('map answer for chapter "${ch.title}" was not valid: ${last?.message}');
  }

  Future<MapProgress> _progress(String bookId, {DateTime? waitingUntil}) async {
    final chapters = await repo.chapters(bookId);
    return MapProgress(
      bookId: bookId,
      mappedChapters: await repo.mappedChapterCount(bookId),
      totalChapters: chapters.length,
      waitingUntil: waitingUntil,
    );
  }
}

String _block(TextUnit u) => '<<unit ${u.index} | ${u.label}>>\n${u.text}\n';

String _userMessage(List<TextUnit> units) => units.map(_block).join('\n');

/// Splits a chapter's units into parts of at most [maxPartChars] characters of message text,
/// never splitting a unit (a single oversized unit becomes its own part).
List<List<TextUnit>> splitParts(List<TextUnit> units) {
  final parts = <List<TextUnit>>[];
  var current = <TextUnit>[];
  var size = 0;
  for (final u in units) {
    final len = _block(u).length + 1;
    if (current.isNotEmpty && size + len > maxPartChars) {
      parts.add(current);
      current = [];
      size = 0;
    }
    current.add(u);
    size += len;
  }
  if (current.isNotEmpty) parts.add(current);
  return parts;
}

/// Reads the model's JSON; throws FormatException when it does not match the schema's shape.
/// Unit numbers outside the chapter are dropped, and concepts left without units are dropped.
List<RawConcept> _parse(String json, Chapter ch) {
  final Object? root;
  try {
    root = jsonDecode(json);
  } on FormatException {
    throw const FormatException('not JSON');
  }
  final list = root is Map ? root['concepts'] : null;
  if (list is! List) throw const FormatException('missing concepts list');
  final out = <RawConcept>[];
  for (final item in list) {
    if (item is! Map) throw const FormatException('concept is not an object');
    final name = item['name'], summary = item['summary'], prereqs = item['prerequisites'], units = item['units'];
    if (name is! String || summary is! String || prereqs is! List || units is! List) {
      throw const FormatException('concept is missing a field');
    }
    final kept = <int>{
      for (final u in units)
        if (u is num && u == u.roundToDouble() && u >= ch.firstUnit && u <= ch.lastUnit) u.toInt()
    }.toList()
      ..sort();
    if (kept.isEmpty || name.trim().isEmpty) continue;
    out.add(RawConcept(name: name, summary: summary, prerequisites: [for (final p in prereqs) if (p is String) p], units: kept));
  }
  return out;
}

class _Merged {
  _Merged(this.name, this.summary);

  final String name;
  final String summary;
  final units = <int>{};
  final prereqs = <String>[];

  void add(RawConcept c) {
    units.addAll(c.units);
    for (final p in c.prerequisites) {
      if (!prereqs.contains(p)) prereqs.add(p);
    }
  }

  RawConcept toRaw() => RawConcept(name: name, summary: summary, prerequisites: prereqs, units: units.toList()..sort());
}
