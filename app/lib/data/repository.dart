import 'dart:convert';
import 'dart:math' as math;

import 'package:sqflite/sqflite.dart';

import '../core/chapter_names.dart';
import '../core/concept_map.dart';

import '../core/leitner.dart';
import '../core/normalize.dart';
import '../core/post.dart';
import '../core/text_unit.dart';
import '../import/extracted_book.dart';

/// A concept as the map pass returns it, before it is merged and stored.
class RawConcept {
  const RawConcept({required this.name, required this.summary, required this.prerequisites, required this.units});

  final String name;
  final String summary;
  final List<String> prerequisites;
  final List<int> units;
}

/// UTC time as fixed-width text, so string order is time order. `toIso8601String` drops the
/// microsecond digits when they are zero ("…00.000Z" sorts after "…00.000020Z").
String sortableTime(DateTime t) {
  final u = t.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  final frac = (u.millisecond * 1000 + u.microsecond).toString().padLeft(6, '0');
  return '${u.year.toString().padLeft(4, '0')}-${two(u.month)}-${two(u.day)}T${two(u.hour)}:${two(u.minute)}:${two(u.second)}.${frac}Z';
}

class Repository {
  Repository(this.db);

  final Database db;

  Future<void> saveBook(ExtractedBook b, {required String filePath}) => db.transaction((tx) async {
        await tx.insert('books', {
          'id': b.bookId,
          'title': b.title,
          'format': b.format,
          'file_path': filePath,
          'added_at': DateTime.now().toUtc().toIso8601String(),
          'status': 'importing',
        });
        final batch = tx.batch();
        for (final c in b.chapters) {
          batch.insert('chapters', {
            'book_id': b.bookId,
            'idx': c.index,
            'title': c.title,
            'first_unit': c.firstUnit,
            'last_unit': c.lastUnit,
          });
        }
        for (final u in b.units) {
          batch.insert('units', {'book_id': b.bookId, 'idx': u.index, 'chapter': u.chapter, 'label': u.label, 'text': u.text});
        }
        await batch.commit(noResult: true);
      });

  Future<String> bookStatus(String bookId) async {
    final rows = await db.query('books', columns: ['status'], where: 'id = ?', whereArgs: [bookId]);
    if (rows.isEmpty) throw StateError('no book $bookId');
    return rows.single['status'] as String;
  }

  /// Every book, oldest first. Pausing is separate from status, so a paused book resumes where it was.
  Future<List<({String id, String title, String status, bool paused})>> books() async {
    final rows = await db.query('books', orderBy: 'added_at, id');
    return [
      for (final r in rows)
        (id: r['id'] as String, title: readable(r['title'] as String), status: r['status'] as String, paused: r['paused'] == 1)
    ];
  }

  Future<void> setPaused(String bookId, bool paused) =>
      db.update('books', {'paused': paused ? 1 : 0}, where: 'id = ?', whereArgs: [bookId]);

  /// Concepts whose posts failed the quote check twice; not planned again until cleared.
  Future<Set<String>> droppedConcepts() async {
    final rows = await db.query('settings', columns: ['key'], where: "key LIKE 'dropped:%'");
    return {for (final r in rows) (r['key'] as String).substring('dropped:'.length)};
  }

  Future<void> markConceptDropped(String conceptId) => setSetting('dropped:$conceptId', DateTime.now().toUtc().toIso8601String());

  Future<String> bookTitle(String bookId) async {
    final rows = await db.query('books', columns: ['title'], where: 'id = ?', whereArgs: [bookId]);
    return rows.isEmpty ? bookId : rows.single['title'] as String;
  }

  /// Where the book's own file is kept, or null for an unknown book.
  Future<String?> bookFile(String bookId) async =>
      (await db.query('books', columns: ['file_path'], where: 'id = ?', whereArgs: [bookId])).firstOrNull?['file_path'] as String?;

  Future<void> setBookStatus(String bookId, String status) =>
      db.update('books', {'status': status}, where: 'id = ?', whereArgs: [bookId]);

  Future<List<Chapter>> chapters(String bookId) async {
    final rows = await db.query('chapters', where: 'book_id = ?', whereArgs: [bookId], orderBy: 'idx');
    return [
      for (final r in rows)
        Chapter(
          index: r['idx'] as int,
          title: r['title'] as String,
          firstUnit: r['first_unit'] as int,
          lastUnit: r['last_unit'] as int,
        )
    ];
  }

  /// Units `from`..`to`, inclusive.
  Future<List<TextUnit>> units(String bookId, {required int from, required int to}) async {
    final rows = await db.query('units',
        where: 'book_id = ? AND idx BETWEEN ? AND ?', whereArgs: [bookId, from, to], orderBy: 'idx');
    return [for (final r in rows) _unit(bookId, r)];
  }

  Future<TextUnit?> unit(String bookId, int index) async {
    final rows = await db.query('units', where: 'book_id = ? AND idx = ?', whereArgs: [bookId, index]);
    return rows.isEmpty ? null : _unit(bookId, rows.single);
  }

  TextUnit _unit(String bookId, Map<String, Object?> r) => TextUnit(
        bookId: bookId,
        index: r['idx'] as int,
        chapter: r['chapter'] as int,
        label: r['label'] as String,
        text: r['text'] as String,
      );

  Future<int?> firstUnmappedChapter(String bookId) async {
    final rows = await db.rawQuery('SELECT MIN(idx) AS i FROM chapters WHERE book_id = ? AND mapped = 0', [bookId]);
    return rows.single['i'] as int?;
  }

  /// Chapters not mapped yet whose map request never failed.
  Future<Set<int>> freshChapters(String bookId) async => {
        for (final r in await db.query('chapters',
            columns: ['idx'], where: 'book_id = ? AND mapped = 0 AND failures = 0', whereArgs: [bookId]))
          r['idx'] as int
      };

  /// Marks a chapter done with no concepts (not teaching content, or its answer keeps failing).
  Future<void> skipChapter(String bookId, int chapter) => db.update('chapters', {'mapped': 1, 'skipped': 1},
      where: 'book_id = ? AND idx = ?', whereArgs: [bookId, chapter]);

  Future<List<int>> skippedChapters(String bookId) async {
    final rows = await db.query('chapters',
        columns: ['idx'], where: 'book_id = ? AND skipped = 1', whereArgs: [bookId], orderBy: 'idx');
    return [for (final r in rows) r['idx'] as int];
  }

  /// Adds one failed map run to the chapter and returns the new total.
  Future<int> recordChapterFailure(String bookId, int chapter) async {
    await db.rawUpdate(
        'UPDATE chapters SET failures = failures + 1 WHERE book_id = ? AND idx = ?', [bookId, chapter]);
    final rows = await db.query('chapters',
        columns: ['failures'], where: 'book_id = ? AND idx = ?', whereArgs: [bookId, chapter]);
    return rows.single['failures'] as int;
  }

  Future<int> mappedChapterCount(String bookId) async {
    final rows = await db.rawQuery('SELECT COUNT(*) AS n FROM chapters WHERE book_id = ? AND mapped = 1', [bookId]);
    return rows.single['n'] as int;
  }

  /// Stores one chapter's concepts, merging by [conceptKey] with the book's existing concepts
  /// (first name and summary win, units are unioned), and marks the chapter mapped
  /// (with [upTo], every chapter from [chapter] to it: a group read in one request). All or nothing.
  Future<void> saveChapterConcepts(String bookId, int chapter, List<RawConcept> concepts, {int? upTo}) async {
    for (final c in concepts) {
      if (c.units.isEmpty) throw ArgumentError('concept "${c.name}" has no units');
      if (conceptKey(c.name).isEmpty) throw ArgumentError('concept name "${c.name}" is empty');
    }
    await db.transaction((tx) async {
      for (final c in concepts) {
        final key = conceptKey(c.name);
        final id = '$bookId:$key';
        await tx.insert('concepts', {'id': id, 'book_id': bookId, 'key': key, 'name': c.name.trim(), 'summary': c.summary.trim()},
            conflictAlgorithm: ConflictAlgorithm.ignore);
        for (final u in c.units) {
          await tx.insert('concept_units', {'concept_id': id, 'unit': u}, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
        for (final p in c.prerequisites) {
          final pk = conceptKey(p);
          if (pk.isEmpty || pk == key) continue;
          await tx.insert('concept_prereq_names', {'concept_id': id, 'prereq_key': pk},
              conflictAlgorithm: ConflictAlgorithm.ignore);
        }
      }
      await tx.update('chapters', {'mapped': 1}, where: 'book_id = ? AND idx BETWEEN ? AND ?', whereArgs: [bookId, chapter, upTo ?? chapter]);
    });
  }

  Future<void> addUsage(String provider, String model, String windowStart,
      {int requests = 1, required int inputTokens, required int outputTokens}) =>
      db.rawInsert('''INSERT INTO usage(provider, model, window_start, requests, input_tokens, output_tokens)
          VALUES(?, ?, ?, ?, ?, ?)
          ON CONFLICT(provider, model, window_start) DO UPDATE SET
            requests = requests + excluded.requests,
            input_tokens = input_tokens + excluded.input_tokens,
            output_tokens = output_tokens + excluded.output_tokens''',
          [provider, model, windowStart, requests, inputTokens, outputTokens]);

  Future<({int requests, int inputTokens, int outputTokens})> usage(
      String provider, String model, String windowStart) async {
    final rows = await db.query('usage',
        where: 'provider = ? AND model = ? AND window_start = ?', whereArgs: [provider, model, windowStart]);
    if (rows.isEmpty) return (requests: 0, inputTokens: 0, outputTokens: 0);
    final r = rows.single;
    return (
      requests: r['requests'] as int,
      inputTokens: r['input_tokens'] as int,
      outputTokens: r['output_tokens'] as int,
    );
  }

  Future<String?> setting(String key) async {
    final rows = await db.query('settings', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.single['value'] as String;
  }

  Future<void> setSetting(String key, String value) =>
      db.insert('settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);

  /// Stores posts; quick checks are always `held` (M6 schedules them into the feed).
  /// With [keepExisting], a post id already stored is left as it is (read, saved, flagged).
  Future<void> savePosts(List<Post> posts, {String status = 'ready', bool keepExisting = false}) async {
    final batch = db.batch();
    for (final p in posts) {
      batch.insert(
          'posts',
          {
            'id': p.id,
            'concept_id': p.conceptId,
            'book_id': p.bookId,
            'kind': p.kind.name,
            'status': p.kind == PostKind.quiz ? 'held' : status,
            'json': jsonEncode(p.toJson()),
            'created_at': sortableTime(p.createdAt),
          },
          conflictAlgorithm: keepExisting ? ConflictAlgorithm.ignore : ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<Post?> postById(String id) async {
    final rows = await db.query('posts', columns: ['json'], where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Post.fromJson(jsonDecode(rows.single['json'] as String) as Map);
  }

  /// "This is wrong" fixed: the old post is kept as `flagged`, the replacement stored in one step.
  /// Only a live post (ready, seen or held) is replaced, once; its bookmark moves to the replacement.
  Future<void> replacePost(String oldId, Post replacement) => db.transaction((tx) async {
        final old = await tx.query('posts', columns: ['saved'], where: "id = ? AND status IN ('ready','seen','held')", whereArgs: [oldId]);
        if (old.isEmpty) return;
        await tx.update('posts', {'status': 'flagged', 'saved': 0}, where: 'id = ?', whereArgs: [oldId]);
        await tx.insert(
            'posts',
            {
              'id': replacement.id,
              'concept_id': replacement.conceptId,
              'book_id': replacement.bookId,
              'kind': replacement.kind.name,
              'status': replacement.kind == PostKind.quiz ? 'held' : 'ready',
              'json': jsonEncode(replacement.toJson()),
              'created_at': sortableTime(replacement.createdAt),
              'saved': old.single['saved'] ?? 0,
            },
            conflictAlgorithm: ConflictAlgorithm.replace);
      });

  /// Posts of paused books neither show nor count as stock (pausing one book must not starve the rest).
  static const _active = 'book_id NOT IN (SELECT id FROM books WHERE paused = 1)';

  /// Current status of these posts (ready, seen, held, dropped); missing ids are left out.
  Future<Map<String, String>> postStatuses(Iterable<String> ids) async {
    final list = ids.toList();
    if (list.isEmpty) return const {};
    final rows = await db.query('posts',
        columns: ['id', 'status'], where: 'id IN (${List.filled(list.length, '?').join(',')})', whereArgs: list);
    return {for (final r in rows) r['id'] as String: r['status'] as String};
  }

  String _kinds(List<PostKind> kinds) => kinds.map((k) => "'${k.name}'").join(',');

  /// Ready posts of these kinds, oldest first (the order they were planned in).
  Future<List<Post>> readyPosts({required List<PostKind> kinds, int limit = 50}) async {
    final rows = await db.query('posts',
        columns: ['json'], where: "status = 'ready' AND kind IN (${_kinds(kinds)}) AND $_active", orderBy: 'created_at, id', limit: limit);
    return [for (final r in rows) Post.fromJson(jsonDecode(r['json'] as String) as Map)];
  }

  Future<int> countReady(List<PostKind> kinds) async {
    final rows = await db.rawQuery("SELECT COUNT(*) AS n FROM posts WHERE status = 'ready' AND kind IN (${_kinds(kinds)}) AND $_active");
    return rows.single['n'] as int;
  }

  /// Concepts that already have a post in any state but dropped (so they are not written twice). A picture of the
  /// book teaches nothing by itself.
  Future<Set<String>> conceptsWithPosts() async {
    final rows = await db.rawQuery("SELECT DISTINCT concept_id FROM posts WHERE status != 'dropped' AND kind != 'figure'");
    return {for (final r in rows) r['concept_id'] as String};
  }

  /// Concepts with a post of one of [kinds] in any state but dropped.
  Future<Set<String>> conceptsWith(List<PostKind> kinds) async {
    final rows = await db.rawQuery("SELECT DISTINCT concept_id FROM posts WHERE status != 'dropped' AND kind IN (${_kinds(kinds)})");
    return {for (final r in rows) r['concept_id'] as String};
  }

  /// Concepts that have a lesson or follow-up of one of [kinds], first taught first.
  Future<List<String>> conceptsInTaughtOrder(List<PostKind> kinds) async {
    final rows = await db.rawQuery("SELECT concept_id, MIN(created_at) AS first FROM posts "
        "WHERE status != 'dropped' AND kind IN (${_kinds(kinds)}) GROUP BY concept_id ORDER BY first, concept_id");
    return [for (final r in rows) r['concept_id'] as String];
  }

  /// Titles already used for a concept's posts and reels, so follow-ups don't repeat them.
  Future<List<String>> postTitles(String conceptId) async => [
        for (final r in await db.query('posts',
            columns: ['json'], where: "concept_id = ? AND kind NOT IN ('quiz','figure') AND status != 'dropped'", whereArgs: [conceptId], orderBy: 'created_at'))
          (jsonDecode(r['json'] as String) as Map)['title'] as String? ?? ''
      ];

  static const _threadKinds = "kind IN ('text','carousel','history','reel','answer','figure') AND status IN ('ready','seen')";

  /// Everything written about one concept, oldest first: its lesson, follow-ups, reels and answers.
  Future<List<Post>> threadPosts(String conceptId) async => [
        for (final r in await db.query('posts',
            columns: ['json'], where: 'concept_id = ? AND $_threadKinds', whereArgs: [conceptId], orderBy: 'created_at, rowid'))
          Post.fromJson(jsonDecode(r['json'] as String) as Map)
      ];

  /// Concept → how many posts its thread holds.
  Future<Map<String, int>> threadSizes() async => {
        for (final r in await db.rawQuery('SELECT concept_id, COUNT(*) AS n FROM posts WHERE $_threadKinds GROUP BY concept_id'))
          r['concept_id'] as String: r['n'] as int
      };

  /// Takes a post out of the app for good (an answer the reader removed).
  Future<void> dropPost(String postId) => db.update('posts', {'status': 'dropped', 'saved': 0}, where: 'id = ?', whereArgs: [postId]);

  /// "Got it" marks, kept as settings `got:<post id>`.
  Future<Set<String>> gotIds() async => (await settingsUnder('got:')).keys.toSet();

  Future<void> setGotIt(String postId, bool on) => on
      ? setSetting('got:$postId', DateTime.now().toUtc().toIso8601String())
      : db.delete('settings', where: 'key = ?', whereArgs: ['got:$postId']);

  /// Pages of a book that share the most words with [words]; a word found on few pages counts for more.
  Future<List<TextUnit>> searchUnits(String bookId, Set<String> words, {int limit = 6}) async {
    final total = (await db.rawQuery('SELECT COUNT(*) AS n FROM units WHERE book_id = ?', [bookId])).single['n'] as int;
    final score = <int, double>{};
    for (final w in words) {
      final like = '%${w.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}')}%';
      final hits = await db.rawQuery(r"SELECT idx FROM units WHERE book_id = ? AND text LIKE ? ESCAPE '\'", [bookId, like]);
      if (hits.isEmpty) continue;
      final weight = math.log(1 + total / hits.length);
      for (final h in hits) {
        score[h['idx'] as int] = (score[h['idx'] as int] ?? 0) + weight;
      }
    }
    final best = score.keys.toList()..sort((a, b) => score[a] != score[b] ? score[b]!.compareTo(score[a]!) : a.compareTo(b));
    return [for (final i in best.take(limit)) (await unit(bookId, i))!];
  }

  /// Settings whose key starts with [prefix], keyed by the rest of the key.
  Future<Map<String, String>> settingsUnder(String prefix) async => {
        for (final r in await db.query('settings', where: 'substr(key, 1, ?) = ?', whereArgs: [prefix.length, prefix]))
          (r['key'] as String).substring(prefix.length): r['value'] as String
      };

  /// The picture posts there are or were, and how many of them are guesses and reels.
  Future<({Set<String> ids, int guesses, int reels})> picturePosts() async {
    final rows = await db.rawQuery("SELECT id, json LIKE '%\"quiz\":%' AS guess, json LIKE '%\"scenes\":%' AS reel FROM posts WHERE kind = 'figure'");
    return (
      ids: {for (final r in rows) r['id'] as String},
      guesses: rows.where((r) => r['guess'] == 1).length,
      reels: rows.where((r) => r['reel'] == 1).length,
    );
  }

  /// Marks a post seen; the first time its concept is seen, its quick check is scheduled. Looking at a picture is
  /// not reading the lesson.
  Future<void> markPostSeen(String postId, {DateTime? at}) => db.transaction((tx) async {
        final when = (at ?? DateTime.now()).toUtc();
        final rows = await tx.query('posts', columns: ['concept_id', 'kind'], where: 'id = ?', whereArgs: [postId]);
        if (rows.isEmpty) return;
        final concept = rows.single['concept_id'];
        await tx.update('posts', {'status': 'seen'}, where: 'id = ?', whereArgs: [postId]);
        if (rows.single['kind'] == PostKind.figure.name) return;
        await tx.insert('seen_concepts', {'concept_id': concept, 'at': when.toIso8601String()},
            conflictAlgorithm: ConflictAlgorithm.ignore);
        await tx.insert('quiz_state', {'concept_id': concept, 'box': 0, 'due': firstCheck(when).toIso8601String()},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      });

  /// Quick checks due by [now]: one held quiz post per due concept of an unpaused book, oldest first.
  Future<List<Post>> dueQuizzes(DateTime now, {int limit = 3}) async {
    final rows = await db.rawQuery('''
        SELECT p.json FROM quiz_state q JOIN posts p ON p.concept_id = q.concept_id
        WHERE q.due IS NOT NULL AND q.due <= ? AND p.kind = 'quiz' AND p.status = 'held' AND p.$_active
        GROUP BY q.concept_id ORDER BY q.due, q.concept_id LIMIT ?''', [now.toUtc().toIso8601String(), limit]);
    return [for (final r in rows) Post.fromJson(jsonDecode(r['json'] as String) as Map)];
  }

  /// Records a quick-check answer: moves the Leitner box and marks the concept passed when correct.
  /// Returns when the next check is due, or null when this was the last one.
  Future<DateTime?> recordAnswer(String conceptId, bool correct, DateTime at) => db.transaction((tx) async {
        final rows = await tx.query('quiz_state', columns: ['box', 'passed'], where: 'concept_id = ?', whereArgs: [conceptId]);
        final box = rows.isEmpty ? 0 : rows.single['box'] as int;
        final passed = (rows.isNotEmpty && rows.single['passed'] == 1) || correct;
        final next = nextCheck(box: box, correct: correct, at: at.toUtc());
        await tx.insert('quiz_state',
            {'concept_id': conceptId, 'box': next.box, 'due': next.due?.toIso8601String(), 'passed': passed ? 1 : 0},
            conflictAlgorithm: ConflictAlgorithm.replace);
        return next.due;
      });

  /// Concept → chapter of its first unit (the learning path's topic).
  Future<Map<String, int>> conceptChapters() async => {
        for (final r in await db.rawQuery('''
            SELECT c.id AS id, u.chapter AS chapter, MIN(cu.unit) AS first FROM concepts c
            JOIN concept_units cu ON cu.concept_id = c.id
            JOIN units u ON u.book_id = c.book_id AND u.idx = cu.unit
            GROUP BY c.id'''))
          r['id'] as String: r['chapter'] as int
      };

  /// '$bookId#$index' → chapter title.
  Future<Map<String, String>> chapterTitles() async => {
        for (final r in await db.query('chapters', columns: ['book_id', 'idx', 'title'])) '${r['book_id']}#${r['idx']}': r['title'] as String
      };

  Future<Set<String>> passedConcepts() async =>
      {for (final r in await db.query('quiz_state', columns: ['concept_id'], where: 'passed = 1')) r['concept_id'] as String};

  /// Flips a post's saved mark; returns the new state.
  Future<bool> toggleSaved(String postId, {DateTime? at}) async {
    await db.rawUpdate('UPDATE posts SET saved = 1 - saved, saved_at = ? WHERE id = ?', [sortableTime(at ?? DateTime.now()), postId]);
    final rows = await db.query('posts', columns: ['saved'], where: 'id = ?', whereArgs: [postId]);
    return rows.isNotEmpty && rows.single['saved'] == 1;
  }

  /// The Saved list: newest save first, seen ones included; dropped and flagged versions left out.
  Future<List<Post>> savedPosts() async => [
        for (final r in await db.query('posts',
            columns: ['json'], where: "saved = 1 AND status NOT IN ('dropped','flagged')", orderBy: 'saved_at DESC, created_at DESC'))
          Post.fromJson(jsonDecode(r['json'] as String) as Map)
      ];

  Future<Set<String>> savedPostIds() async =>
      {for (final r in await db.query('posts', columns: ['id'], where: 'saved = 1')) r['id'] as String};

  /// "⚠ This is wrong" notes; M7 regenerates flagged posts.
  Future<void> addFlag(String postId, String note) =>
      db.insert('flags', {'post_id': postId, 'note': note.trim(), 'at': DateTime.now().toUtc().toIso8601String()});

  Future<List<String>> flags(String postId) async => [
        for (final r in await db.query('flags', columns: ['note'], where: 'post_id = ?', whereArgs: [postId], orderBy: 'at'))
          r['note'] as String
      ];

  /// Per book: chapters, mapped chapters, concepts, seen concepts.
  /// Pages or sections per book.
  Future<Map<String, int>> unitCounts() async => {
        for (final r in await db.rawQuery('SELECT book_id, COUNT(*) AS n FROM units GROUP BY book_id')) r['book_id'] as String: r['n'] as int
      };

  Future<Map<String, ({int chapters, int mapped, int concepts, int seen})>> bookProgress() async {
    final out = <String, ({int chapters, int mapped, int concepts, int seen})>{};
    final ch = await db.rawQuery('SELECT book_id, COUNT(*) AS n, SUM(mapped) AS m FROM chapters GROUP BY book_id');
    final co = {
      for (final r in await db.rawQuery('SELECT book_id, COUNT(*) AS n FROM concepts GROUP BY book_id')) r['book_id']: r['n'] as int
    };
    final se = {
      for (final r in await db.rawQuery(
          'SELECT c.book_id, COUNT(*) AS n FROM seen_concepts s JOIN concepts c ON c.id = s.concept_id GROUP BY c.book_id'))
        r['book_id']: r['n'] as int
    };
    for (final r in ch) {
      final id = r['book_id'] as String;
      out[id] = (chapters: r['n'] as int, mapped: (r['m'] as int?) ?? 0, concepts: co[id] ?? 0, seen: se[id] ?? 0);
    }
    return out;
  }

  /// A book's concept map from a feed pack (Claude Code mode), merged by concept id: concepts the phone
  /// already has keep their id and name (posts, progress and quiz state point at them); new ones are
  /// added. Marks every chapter mapped and the book ready.
  Future<void> saveImportedMap(String bookId, ConceptMap map) => db.transaction((tx) async {
        final batch = tx.batch();
        for (final c in map.concepts.values.where((c) => c.bookId == bookId)) {
          batch.insert('concepts', {'id': c.id, 'book_id': bookId, 'key': c.key, 'name': c.name, 'summary': c.summary},
              conflictAlgorithm: ConflictAlgorithm.ignore);
          for (final u in c.units.toSet()) {
            batch.insert('concept_units', {'concept_id': c.id, 'unit': u}, conflictAlgorithm: ConflictAlgorithm.ignore);
          }
          for (final pre in map.prereqsOf(c.id)) {
            batch.insert('concept_prereq_names', {'concept_id': c.id, 'prereq_key': pre.substring(bookId.length + 1)},
                conflictAlgorithm: ConflictAlgorithm.ignore);
          }
        }
        batch.update('chapters', {'mapped': 1}, where: 'book_id = ?', whereArgs: [bookId]);
        batch.update('books', {'status': 'ready'}, where: 'id = ?', whereArgs: [bookId]);
        await batch.commit(noResult: true);
      });

  Future<Set<String>> seenConcepts() async =>
      {for (final r in await db.query('seen_concepts', columns: ['concept_id'])) r['concept_id'] as String};

  /// Concept → when it was first read.
  Future<Map<String, DateTime>> seenTimes() async => {
        for (final r in await db.query('seen_concepts')) r['concept_id'] as String: DateTime.parse(r['at'] as String)
      };

  Future<void> linkConcepts(String a, String b) async {
    if (a == b) return;
    final batch = db.batch()
      ..insert('concept_links', {'a': a, 'b': b}, conflictAlgorithm: ConflictAlgorithm.ignore)
      ..insert('concept_links', {'a': b, 'b': a}, conflictAlgorithm: ConflictAlgorithm.ignore);
    await batch.commit(noResult: true);
  }

  /// Every book's concepts; prerequisites resolve by key within the same book, unknown ones drop.
  Future<ConceptMap> loadMap() async {
    final units = <String, List<int>>{};
    for (final r in await db.query('concept_units', orderBy: 'concept_id, unit')) {
      (units[r['concept_id'] as String] ??= []).add(r['unit'] as int);
    }
    final concepts = <String, Concept>{
      for (final r in await db.query('concepts'))
        r['id'] as String: Concept(
          id: r['id'] as String,
          bookId: r['book_id'] as String,
          key: r['key'] as String,
          name: r['name'] as String,
          summary: r['summary'] as String,
          units: units[r['id']] ?? const [],
        ),
    };
    final prereqs = <String, Set<String>>{};
    for (final r in await db.query('concept_prereq_names')) {
      final id = r['concept_id'] as String;
      final c = concepts[id];
      if (c == null) continue;
      final target = '${c.bookId}:${r['prereq_key']}';
      if (concepts.containsKey(target) && target != id) (prereqs[id] ??= {}).add(target);
    }
    final links = <String, Set<String>>{};
    for (final r in await db.query('concept_links')) {
      final a = r['a'] as String, b = r['b'] as String;
      if (concepts.containsKey(a) && concepts.containsKey(b)) (links[a] ??= {}).add(b);
    }
    return ConceptMap(concepts: concepts, prereqs: prereqs, links: links);
  }
}
