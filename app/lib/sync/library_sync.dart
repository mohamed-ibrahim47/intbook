import 'dart:convert';

import '../core/feed_pack.dart';
import '../core/post.dart';
import '../core/quote_check.dart';
import '../core/text_unit.dart';
import '../data/repository.dart';
import '../engine/language.dart';
import 'github.dart';

/// What one push or pull did.
class SyncResult {
  const SyncResult({this.pushedBooks = 0, this.maps = 0, this.imported = 0, this.rejected = 0, this.errors = const []});
  final int pushedBooks;

  /// Concept maps and posts that came in, and posts refused by the quote check.
  final int maps;
  final int imported;
  final int rejected;

  /// One readable line per file that could not be used.
  final List<String> errors;
}

/// Two-way sync with the reader's private `intbook-library` repo (design §5.2, Claude Code mode).
///
/// Push: each book's extracted text once (`books/<id>/book.json` + `pages.jsonl`, never the PDF/EPUB),
/// and `state/*.json` whenever it changed. Pull: `books/<id>/map.json` and `feed/*.json` from `main` and
/// every `claude/*` branch, each file once (remembered by blob sha), every post quote-checked.
class LibrarySync {
  LibrarySync({required this.repo, required this.remote, this.branch = 'main', DateTime Function()? now}) : _now = now ?? DateTime.now;

  final Repository repo;
  final GitHubRepo remote;

  /// The repo's default branch: where the app pushes, and read alongside every `claude/*` branch.
  final String branch;
  final DateTime Function() _now;

  static const _imported = 'cc:imported';
  static const _rejected = 'cc:rejected';
  static const _state = 'cc:state';

  Future<SyncResult> push() async {
    final files = <String, List<int>>{};
    final newBooks = <String>[];
    for (final b in await repo.books()) {
      if (await repo.setting('cc:pushed:${b.id}') != null) continue;
      final chapters = await repo.chapters(b.id);
      final units = await repo.units(b.id, from: 0, to: 1 << 30);
      if (units.isEmpty) continue; // still importing
      files['books/${b.id}/book.json'] = utf8.encode(jsonEncode({'bookId': b.id, 'title': b.title, 'chapters': [for (final c in chapters) c.toJson()]}));
      files['books/${b.id}/pages.jsonl'] = utf8.encode([
        for (final u in units) jsonEncode({'unit': u.index, 'chapter': u.chapter, 'label': u.label, 'text': u.text})
      ].join('\n'));
      newBooks.add(b.id);
    }

    // Concept maps live on the default branch, so every later Claude Code session (on any branch)
    // finds them and never maps a book twice; that includes maps the app built itself.
    final maps = <String, String>{};
    final conceptMap = await repo.loadMap();
    for (final b in await repo.books()) {
      final own = conceptMap.concepts.values.where((c) => c.bookId == b.id).toList()..sort((x, y) => x.id.compareTo(y.id));
      if (own.isEmpty) continue;
      final text = const JsonEncoder.withIndent('  ').convert({
        'schemaVersion': feedPackSchemaVersion,
        'bookId': b.id,
        'title': b.title,
        'chapters': [for (final c in await repo.chapters(b.id)) c.toJson()],
        'concepts': [
          for (final c in own)
            {'id': c.id, 'name': c.name, 'summary': c.summary, 'units': List<int>.of(c.units), 'prerequisites': conceptMap.prereqsOf(c.id).toList()..sort()}
        ],
      });
      if (await repo.setting('cc:map:${b.id}') != text) maps[b.id] = text;
    }
    for (final e in maps.entries) {
      files['books/${e.key}/map.json'] = utf8.encode(e.value);
    }

    final state = await _stateFiles();
    final stateText = jsonEncode(state);
    if (newBooks.isEmpty && maps.isEmpty && await repo.setting(_state) == stateText) return const SyncResult();
    for (final e in state.entries) {
      files[e.key] = utf8.encode(const JsonEncoder.withIndent('  ').convert(e.value));
    }
    await remote.commitFiles(files, newBooks.isEmpty ? 'app: progress' : 'app: add ${newBooks.join(', ')}', branch: branch);
    for (final id in newBooks) {
      await repo.setSetting('cc:pushed:$id', '1');
    }
    for (final e in maps.entries) {
      await repo.setSetting('cc:map:${e.key}', e.value);
    }
    await repo.setSetting(_state, stateText);
    return SyncResult(pushedBooks: newBooks.length);
  }

  Future<Map<String, Object?>> _stateFiles() async {
    final quiz = await repo.db.query('quiz_state', orderBy: 'concept_id');
    final flags = await repo.db.rawQuery(
        "SELECT f.post_id, f.note, p.concept_id, p.kind FROM flags f JOIN posts p ON p.id = f.post_id WHERE p.status IN ('ready','seen','held') ORDER BY f.at");
    return {
      'state/progress.json': {
        'seen': (await repo.seenConcepts()).toList()..sort(),
        'passed': (await repo.passedConcepts()).toList()..sort(),
        'written': (await repo.conceptsWithPosts()).toList()..sort(),
        'history': (await repo.conceptsWith(const [PostKind.history])).toList()..sort(),
        'quiz': [for (final q in quiz) {'concept': q['concept_id'], 'box': q['box'], 'due': q['due']}],
      },
      'state/settings.json': {
        'language': await postLanguage(repo),
        'history': await repo.setting('history') == '1',
        'paused': [for (final b in await repo.books()) if (b.paused) b.id]..sort(),
      },
      'state/flags.json': {
        'flags': [for (final f in flags) {'postId': f['post_id'], 'conceptId': f['concept_id'], 'kind': f['kind'], 'note': f['note']}],
        'rejected': await _rejectedList(),
      },
    };
  }

  Future<List<Map<String, Object?>>> _rejectedList() async {
    final raw = await repo.setting(_rejected);
    return raw == null ? [] : [for (final r in jsonDecode(raw) as List) (r as Map).cast<String, Object?>()];
  }

  Future<SyncResult> pull() async {
    final imported = {...?(await _jsonSetting(_imported) as List?)?.cast<String>()};
    final heads = await remote.branchHeads();
    final maps = <String, String>{}, feeds = <String, String>{}; // blob sha → path
    final seenHeads = <String, String>{};
    for (final e in heads.entries) {
      if (e.key != branch && !e.key.startsWith('claude/')) continue;
      if (await repo.setting('cc:head:${e.key}') == e.value) continue;
      for (final f in (await remote.tree(e.value)).entries) {
        if (imported.contains(f.value)) continue;
        if (RegExp(r'^books/[^/]+/map\.json$').hasMatch(f.key)) maps[f.value] = f.key;
        if (RegExp(r'^feed/[^/]+\.json$').hasMatch(f.key)) feeds[f.value] = f.key;
      }
      seenHeads[e.key] = e.value;
    }

    final errors = <String>[];
    var count = 0, rejected = 0, mapCount = 0;
    final books = {for (final b in await repo.books()) b.id};

    for (final e in maps.entries) {
      try {
        final map = mapFileFromJson(await _blobJson(e.key));
        final bookId = map.concepts.values.isEmpty ? null : map.concepts.values.first.bookId;
        final declared = e.value.split('/')[1];
        if (!books.contains(declared) || (bookId != null && bookId != declared)) throw FeedPackError('not a book on this phone');
        await repo.saveImportedMap(declared, map);
        mapCount++;
      } on GitHubError {
        rethrow; // nothing is saved: the next pull tries again
      } on Object catch (err) {
        errors.add('${e.value}: ${_why(err)}'); // bad content: reported once, not retried
      }
      imported.add(e.key);
    }

    // Rejections from earlier pulls clear when a post of the same concept and kind passes; this
    // pull's own rejections always stay.
    final earlier = await _rejectedList();
    final fresh = <Map<String, Object?>>[];
    var order = 0;
    final base = _now().toUtc();
    final sorted = feeds.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    for (final e in sorted) {
      try {
        final posts = postsFileFromJson(await _blobJson(e.key));
        final concepts = (await repo.loadMap()).concepts;
        final good = <Post>[];
        for (final p in posts) {
          final reason = await _problem(p, concepts.containsKey(p.conceptId) && books.contains(p.bookId));
          if (reason == null) {
            good.add(p);
          } else {
            rejected++;
            fresh.add({'postId': p.id, 'conceptId': p.conceptId, 'kind': p.kind.name, 'reason': reason});
          }
        }
        for (final raw in good) {
          // The pack's order is Claude's learning order: keep it in the feed (posts sort by time).
          final p = Post.fromJson({...raw.toJson(), 'createdAt': base.add(Duration(microseconds: order++)).toIso8601String()});
          final old = await _flaggedLive(p);
          if (old == null) {
            await repo.savePosts([p], keepExisting: true);
          } else {
            await repo.replacePost(old, p);
          }
          earlier.removeWhere((r) => r['conceptId'] == p.conceptId && _group(r['kind']) == _group(p.kind.name));
        }
        count += good.length;
      } on GitHubError {
        rethrow;
      } on Object catch (err) {
        errors.add('${e.value}: ${_why(err)}');
      }
      imported.add(e.key);
    }

    await repo.setSetting(_rejected, jsonEncode([...earlier, ...fresh]));
    await repo.setSetting(_imported, jsonEncode(imported.toList()));
    for (final h in seenHeads.entries) {
      await repo.setSetting('cc:head:${h.key}', h.value);
    }
    return SyncResult(maps: mapCount, imported: count, rejected: rejected, errors: errors);
  }

  /// Why a post can't be shown, or null. Book posts must cite their pages; history cards cite the web.
  Future<String?> _problem(Post p, bool known) async {
    if (!known) return 'concept';
    if (p.kind == PostKind.figure) return 'kind'; // only this phone makes those, from the book itself
    if (p.kind == PostKind.history) return null;
    final units = <(String, int), TextUnit?>{};
    for (final c in p.citations) {
      for (final i in [c.unit, c.unit + 1]) {
        units[(c.bookId, i)] ??= await repo.unit(c.bookId, i);
      }
    }
    return allQuotesFound(p.citations, (b, i) => units[(b, i)]) ? null : 'quote';
  }

  /// Text and carousel posts teach the same thing in two shapes: a rewrite may switch between them.
  static String? _group(Object? kind) => kind == 'carousel' ? 'text' : kind as String?;

  /// A live post of the same concept and kind (text and carousel count as one) that the reader
  /// flagged: the new post replaces it.
  Future<String?> _flaggedLive(Post p) async {
    final kinds = _group(p.kind.name) == 'text' ? ['text', 'carousel'] : [p.kind.name];
    final rows = await repo.db.rawQuery(
        "SELECT p.id FROM posts p WHERE p.concept_id = ? AND p.kind IN (${kinds.map((_) => '?').join(',')}) AND p.id != ? "
        "AND p.status IN ('ready','seen','held') AND EXISTS (SELECT 1 FROM flags f WHERE f.post_id = p.id) LIMIT 1",
        [p.conceptId, ...kinds, p.id]);
    return rows.isEmpty ? null : rows.single['id'] as String;
  }

  Future<Map<String, Object?>> _blobJson(String sha) async {
    final Object? j;
    try {
      j = jsonDecode(utf8.decode(await remote.blob(sha)));
    } on FormatException {
      throw FeedPackError('not valid JSON');
    }
    if (j is! Map) throw FeedPackError('not a JSON object');
    return j.cast<String, Object?>();
  }

  Future<Object?> _jsonSetting(String key) async {
    final raw = await repo.setting(key);
    return raw == null ? null : jsonDecode(raw);
  }

  static String _why(Object e) => switch (e) {
        FeedPackError(:final message) => message,
        GitHubError(:final message) => message,
        _ => 'could not be read',
      };
}
