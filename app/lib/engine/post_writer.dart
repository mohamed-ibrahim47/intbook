import 'dart:convert';

import '../core/concept_map.dart';
import '../core/feed_pack.dart';
import '../core/post.dart';
import '../core/quote_check.dart';
import '../core/text_unit.dart';
import '../data/repository.dart';
import 'json_call.dart';
import 'language.dart';
import 'prompts.dart';
import 'provider.dart';

const writeTask = 'write_posts';

/// Largest user message for one writer request, in characters.
const maxWriteChars = 60000;

/// One concept to write. [seenElsewhere] is the linked concept the reader already learned in another
/// book: the writer then makes a short "what this book adds" post instead of a full lesson.
class WriteJob {
  const WriteJob({required this.concept, this.reel = false, this.seenElsewhere, this.flagNote, this.flaggedText});

  final Concept concept;
  final bool reel;
  final Concept? seenElsewhere;

  /// "⚠ This is wrong": the reader's note and the flagged version's text (regeneration).
  final String? flagNote;
  final String? flaggedText;
}

class WriteResult {
  const WriteResult({required this.posts, required this.dropped});

  final List<Post> posts;

  /// Concept ids whose answer failed the quote check twice.
  final List<String> dropped;
}

/// Writes posts for up to a few concepts of one book in one request (design §5.4). Every item must
/// cite units the map recorded for its concept with quotes found in their text; a failing concept is
/// asked for once more with a stricter note, then dropped. Passing posts are stored as ready.
class PostWriter {
  PostWriter({required this.provider, required this.prompts, required this.repo, DateTime Function()? now})
      : _now = now ?? DateTime.now;

  final AiProvider provider;
  final Prompts prompts;
  final Repository repo;
  final DateTime Function() _now;

  /// [save] false returns the posts without storing them (regeneration stores only the one it replaces).
  /// [fast] uses the cheap model: it answers in seconds, for a reader who has nothing to read yet.
  Future<WriteResult> write(List<WriteJob> jobs, {bool save = true, bool fast = false}) async {
    if (jobs.isEmpty) return const WriteResult(posts: [], dropped: []);
    final bookId = jobs.first.concept.bookId;
    if (jobs.any((j) => j.concept.bookId != bookId)) throw ArgumentError('all jobs of one write share a book');

    final sent = await unitsFor(repo, [for (final j in jobs) j.concept]);
    final language = await postLanguage(repo);
    final posts = <Post>[];
    var pending = jobs;
    for (var attempt = 0; attempt < 2 && pending.isNotEmpty; attempt++) {
      final items = await completeParsed(provider, await _request(pending, sent, language, strict: attempt > 0, fast: fast), itemsByConcept);
      final failed = <WriteJob>[];
      final passed = <Post>[];
      for (final j in pending) {
        final item = items[j.concept.id];
        final made = item == null ? null : await _gate(j, item, sent[j.concept.id]!, posts.length + passed.length, language, reelOptional: attempt > 0);
        if (made == null) {
          failed.add(j);
        } else {
          passed.addAll(made);
        }
      }
      // Saved per attempt, so posts already paid for survive a quota stop on the retry.
      if (save) await repo.savePosts(passed);
      posts.addAll(passed);
      pending = failed;
    }
    return WriteResult(posts: posts, dropped: [for (final j in pending) j.concept.id]);
  }

  Future<AiRequest> _request(List<WriteJob> jobs, Map<String, List<TextUnit>> sent, String language, {required bool strict, bool fast = false}) async {
    final b = StringBuffer(languageLine(language))..write('CONCEPTS\n');
    for (final j in jobs) {
      final c = j.concept;
      final units = sent[c.id]!.map((u) => u.index).join(', ');
      b.write('- ${c.id} | ${c.name} | ${c.summary} | units: $units | reel: ${j.reel && j.seenElsewhere == null ? 'yes' : 'no'}');
      final s = j.seenElsewhere;
      if (s != null) b.write(' | seen before: ${s.name} (${await repo.bookTitle(s.bookId)}): ${s.summary}');
      b.writeln();
    }
    final flagged = [for (final j in jobs) if (j.flagNote != null) j];
    if (flagged.isNotEmpty) {
      b.writeln('\nFLAGGED');
      for (final j in flagged) {
        b.writeln('- ${j.concept.id}: the reader says the previous version was wrong: "${j.flagNote}"');
        if (j.flaggedText != null) b.writeln('  previous version: ${j.flaggedText}');
      }
      b.writeln('Rewrite these strictly from the units. Fix what the reader reports when the units support it; '
          'never add anything the units do not say.');
    }
    if (strict || flagged.isNotEmpty) {
      b.writeln('\nIMPORTANT: ${strict ? 'the previous answer for these concepts failed the check. ' : ''}Copy every quote character '
          'for character from the units listed for its concept, and give that unit number.');
    }
    b
      ..writeln()
      ..write(unitBlocks(sent));
    return AiRequest(task: writeTask, system: prompts.system(writeTask), user: b.toString(), schema: prompts.schema(writeTask), tier: fast ? ModelTier.cheap : ModelTier.writer);
  }

  /// Builds the concept's posts, or null when any part fails the source-of-truth rules. With [reelOptional]
  /// (the second try) a bad reel is only left out: it must not cost the reader a good lesson.
  Future<List<Post>?> _gate(WriteJob j, Map item, List<TextUnit> sent, int order, String language, {required bool reelOptional}) async {
    final c = j.concept;
    Future<List<Citation>?> cites(Object? raw) => checkedCitations(repo, c, sent, raw);

    try {
      final post = item['post'], quiz = item['quiz'], reel = item['reel'];
      if (post is! Map || quiz is! Map) return null;
      final postCites = await cites(post['citations']);
      final quizCites = await cites(quiz['citations']);
      if (postCites == null || quizCites == null) return null;
      final adds = j.seenElsewhere != null;
      final wantReel = j.reel && !adds;
      List<Citation>? reelCites;
      var scenes = const <ReelScene>[];
      if (wantReel) {
        reelCites = reel is Map ? await cites(reel['citations']) : null;
        if (reelCites != null) {
          try {
            scenes = [for (final s in ((reel as Map)['scenes'] is List ? reel['scenes'] as List : const [])) if (s is Map) ReelScene.fromJson(s)];
          } on FeedPackError {
            // left empty: no usable reel
          }
        }
        if (scenes.isEmpty && !reelOptional) return null;
      }

      final base = _now().toUtc();
      var n = 0;
      Post make(PostKind kind, List<Citation> cs, {String title = '', String body = '', List<Slide> slides = const [], Diagram? diagram,
          List<ReelScene> scenes = const [], Quiz? q}) {
        final at = base.add(Duration(microseconds: order * 10 + n++));
        return Post(
          id: '${c.id}#${kind.name}#${at.microsecondsSinceEpoch}',
          conceptId: c.id,
          bookId: c.bookId,
          kind: kind,
          language: language,
          source: SourceLabel.book,
          citations: cs,
          title: title,
          body: body,
          slides: slides,
          diagram: diagram,
          scenes: scenes,
          quiz: q,
          adds: adds && kind != PostKind.quiz,
          createdAt: at,
        );
      }

      final slides = [for (final s in (post['slides'] is List ? post['slides'] as List : const [])) if (s is Map) Slide.fromJson(s)];
      final carousel = !adds && post['kind'] == 'carousel' && slides.length >= 2;
      final out = [
        make(carousel ? PostKind.carousel : PostKind.text, postCites,
            title: '${post['title'] ?? c.name}',
            body: '${post['body'] ?? ''}',
            slides: carousel ? slides : const [],
            diagram: carousel ? null : postDiagram(post['diagram'])),
        make(PostKind.quiz, quizCites, title: c.name, q: Quiz.fromJson(quiz)),
      ];
      if (scenes.isNotEmpty) out.add(make(PostKind.reel, reelCites!, title: '${(reel as Map)['title'] ?? c.name}', scenes: scenes));
      return out;
    } on FeedPackError {
      return null;
    }
  }
}

/// Each concept gets an equal share of the message; its units go in order until the share is used
/// (always at least one). Returns the units actually sent, per concept.
Future<Map<String, List<TextUnit>>> unitsFor(Repository repo, List<Concept> concepts) async {
  final share = (maxWriteChars - 400 * concepts.length) ~/ concepts.length;
  final out = <String, List<TextUnit>>{};
  for (final c in concepts) {
    final units = <TextUnit>[];
    var size = 0;
    for (final i in c.units) {
      final u = await repo.unit(c.bookId, i);
      if (u == null) continue;
      final len = unitBlock(u).length;
      if (units.isNotEmpty && size + len > share) break;
      if (units.isEmpty && len > share) {
        final room = (share - (len - u.text.length)).clamp(0, u.text.length);
        units.add(TextUnit(bookId: u.bookId, index: u.index, chapter: u.chapter, label: u.label, text: u.text.substring(0, room)));
        break;
      }
      units.add(u);
      size += len;
    }
    out[c.id] = units;
  }
  return out;
}

/// The model's citations, or null unless every one quotes a unit sent for [c], word for word.
Future<List<Citation>?> checkedCitations(Repository repo, Concept c, List<TextUnit> sent, Object? raw) async {
  if (raw is! List || raw.isEmpty) return null;
  final allowed = {for (final u in sent) u.index};
  final out = <Citation>[];
  for (final x in raw) {
    if (x is! Map || x['unit'] is! int || x['quote'] is! String) return null;
    final cite = Citation(bookId: c.bookId, unit: x['unit'] as int, quote: x['quote'] as String);
    if (!allowed.contains(cite.unit)) return null;
    final verdict = checkQuote(cite, await repo.unit(c.bookId, cite.unit), next: await repo.unit(c.bookId, cite.unit + 1));
    if (verdict != QuoteVerdict.found) return null;
    out.add(cite);
  }
  return out;
}

/// The book text of every unit sent, each once, in book order.
String unitBlocks(Map<String, List<TextUnit>> sent) {
  final all = {for (final us in sent.values) for (final u in us) u.index: u}.values.toList()
    ..sort((a, x) => a.index.compareTo(x.index));
  return [for (final u in all) '${unitBlock(u)}\n'].join();
}

String unitBlock(TextUnit u) => '<<unit ${u.index} | ${u.label}>>\n${u.text}\n';

/// Items by concept id. Only the top-level shape is enforced here; each item is checked by the gate.
Map<String, Map> itemsByConcept(String json) {
  final Object? root;
  try {
    root = jsonDecode(json);
  } on FormatException {
    throw const FormatException('not JSON');
  }
  final items = root is Map ? root['items'] : null;
  if (items is! List) throw const FormatException('missing items list');
  return {
    for (final i in items)
      if (i is Map && i['concept'] is String) i['concept'] as String: i,
  };
}
