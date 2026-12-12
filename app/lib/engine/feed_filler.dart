import '../core/concept_map.dart';
import '../core/ordering.dart';
import '../core/post.dart';
import '../data/repository.dart';
import 'book_matcher.dart';
import 'history_writer.dart';
import 'map_builder.dart';
import 'post_writer.dart';
import 'prompts.dart';
import 'provider.dart';

const feedKinds = [PostKind.text, PostKind.carousel];

/// Concepts per writer request.
const conceptsPerWrite = 4;

/// Unseen history cards kept ready when history mode is on (setting `history` = '1').
const historyTarget = 3;

/// Fills in which a concept's write (or a book's matching) failed with a non-transient error
/// before it is given up: dropped from planning / marked matched.
const maxWriteFailures = 3;

/// 401/403, or Gemini's 400 "API key not valid".
bool isKeyRejection(ProviderError e) => e.account && !e.billing;

class FillResult {
  const FillResult(
      {this.written = 0,
      this.dropped = 0,
      this.waitingUntil,
      this.mappingBooks = const [],
      this.errors = const [],
      this.keyRejected = false,
      this.billing = false});

  /// The account has no credit left (Claude API): the fill stopped at the first request.
  final bool billing;

  /// The provider refused the key (wrong, revoked or restricted): only the reader can fix that.
  final bool keyRejected;

  /// Feed posts (text / carousel) written in this run.
  final int written;
  final int dropped;

  /// Set when the daily quota ran out; the next fill after this time continues.
  final DateTime? waitingUntil;

  /// Books whose map is still being built (their posts wait for it).
  final List<String> mappingBooks;

  /// Non-quota failures, one line each (the fill carries on with other books).
  final List<String> errors;
}

/// Generate ahead (design §5.5): finish maps, link books, then keep [target] unseen feed posts and
/// [reelTarget] reels ready, in concept-graph order across active books.
class FeedFiller {
  FeedFiller({required this.provider, required this.prompts, required this.repo, this.target = 20, this.reelTarget = 5})
      : _mapper = MapBuilder(provider: provider, prompts: prompts, repo: repo),
        _matcher = BookMatcher(provider: provider, prompts: prompts, repo: repo),
        _writer = PostWriter(provider: provider, prompts: prompts, repo: repo),
        _history = HistoryWriter(provider: provider, prompts: prompts, repo: repo);

  final AiProvider provider;
  final Prompts prompts;
  final Repository repo;
  final int target;
  final int reelTarget;
  final MapBuilder _mapper;
  final BookMatcher _matcher;
  final PostWriter _writer;
  final HistoryWriter _history;
  bool _running = false;

  Future<FillResult> fill() async {
    if (_running) return const FillResult();
    _running = true;
    try {
      return await _fill();
    } finally {
      _running = false;
    }
  }

  Future<FillResult> _fill() async {
    final errors = <String>[];
    var keyRejected = false, billing = false;
    void failed(String what, ProviderError e) {
      errors.add('$what$e');
      if (e.account) {
        // Every other request would fail the same way: stop here, before any failure counter moves.
        billing = e.billing;
        keyRejected = !e.billing;
        throw _AccountStop();
      }
    }
    final mapping = <String>[];
    var written = 0, dropped = 0;
    DateTime? mapWait;
    FillResult result({DateTime? waitingUntil}) => FillResult(
        written: written,
        dropped: dropped,
        waitingUntil: waitingUntil ?? mapWait,
        mappingBooks: mapping,
        errors: errors,
        keyRejected: keyRejected,
        billing: billing);

    try {
      // 1. Maps first: a book's posts start only when its whole map is done.
      // A map waiting for quota stops mapping only: ready books still get posts (other model / share).
      for (final b in (await repo.books()).where((b) => !b.paused && b.status != 'ready')) {
        if (mapWait != null) {
          mapping.add(b.id);
          continue;
        }
        try {
          final p = await _mapper.buildAll(b.id);
          mapWait = p.waitingUntil;
          if (!p.done) mapping.add(b.id);
        } on ProviderError catch (e) {
          mapping.add(b.id);
          failed('${b.title}: ', e);
        }
      }

      // 2. Link each newly ready book to the others, once.
      final books = await repo.books();
      final ready = {for (final b in books) if (b.status == 'ready' && !b.paused) b.id};
      for (final id in ready) {
        if (await repo.setting('matched:$id') != null) continue;
        try {
          await _matcher.match(id);
        } on ProviderError catch (e) {
          failed('matching ${books.firstWhere((b) => b.id == id).title}: ', e);
          if (!e.transient && await _failure('matchfail:$id') >= maxWriteFailures) {
            await repo.setSetting('matched:$id', 'gave up');
          }
        }
      }

      // 3. Write ahead.
      final need = target - await repo.countReady(feedKinds);
      var reels = reelTarget - await repo.countReady(const [PostKind.reel]);
      if (need > 0 || reels > 0) {
        final map = await repo.loadMap();
        final seen = await repo.seenConcepts();
        final taught = {...seen, ...await repo.conceptsWithPosts()};
        final planned = {...taught, ...await repo.droppedConcepts()};
        final known = {...planned, for (final id in map.concepts.keys) if (map.linkedTo(id).any(planned.contains)) id};
        final next = nextConcepts(map, planned,
            count: need > reels ? need : reels, pausedBooks: {for (final b in books) if (!ready.contains(b.id)) b.id}, alsoKnown: known);

        final byBook = <String, List<WriteJob>>{};
        final thisFill = <String>{};
        for (final c in next) {
          final twins = map.linkedTo(c.id);
          // A twin with posts (or seen) is taught first: this one becomes "what this book adds".
          // A twin planned earlier in this same fill: wait for the next fill, so the full lesson comes first.
          if (twins.any(thisFill.contains) && !twins.any(taught.contains)) continue;
          thisFill.add(c.id);
          final twin = twins.where(taught.contains).map((id) => map.concepts[id]).whereType<Concept>().firstOrNull;
          final reel = twin == null && reels > 0;
          if (reel) reels--;
          (byBook[c.bookId] ??= []).add(WriteJob(concept: c, reel: reel, seenElsewhere: twin));
        }
        for (final jobs in byBook.values) {
          for (var i = 0; i < jobs.length; i += conceptsPerWrite) {
            final chunk = jobs.sublist(i, i + conceptsPerWrite > jobs.length ? jobs.length : i + conceptsPerWrite);
            try {
              final r = await _writer.write(chunk);
              written += r.posts.where((p) => feedKinds.contains(p.kind)).length;
              dropped += r.dropped.length;
              for (final id in r.dropped) {
                await repo.markConceptDropped(id);
              }
            } on ProviderError catch (e) {
              failed('writing posts: ', e);
              if (e.transient) continue;
              for (final j in chunk) {
                if (await _failure('writefail:${j.concept.id}') >= maxWriteFailures) {
                  await repo.markConceptDropped(j.concept.id);
                  dropped++;
                }
              }
            }
          }
        }
      }

      // 4. History cards (history mode): a few ready, only for concepts already taught, one each.
      if (await repo.setting('history') == '1') {
        final want = historyTarget - await repo.countReady(const [PostKind.history]);
        if (want > 0) {
          final map = await repo.loadMap();
          final taught = await repo.conceptsWith([...feedKinds, PostKind.quiz]);
          final done = await repo.conceptsWith(const [PostKind.history]);
          final todo = [
            for (final c in map.concepts.values)
              if (ready.contains(c.bookId) && taught.contains(c.id) && !done.contains(c.id)) c
          ]..sort((a, b) => a.bookId != b.bookId ? a.bookId.compareTo(b.bookId) : a.firstUnit.compareTo(b.firstUnit));
          final batch = <Concept>[];
          for (final c in todo) {
            if (batch.length >= (want < conceptsPerWrite ? want : conceptsPerWrite)) break;
            // A concept the model keeps skipping is given up, so it can't block history (M7 review I-2).
            if ((int.tryParse(await repo.setting('historyfail:${c.id}') ?? '') ?? 0) >= maxWriteFailures) continue;
            batch.add(c);
          }
          if (batch.isNotEmpty) {
            try {
              final made = {for (final p in await _history.write(batch)) p.conceptId};
              for (final c in batch) {
                if (!made.contains(c.id)) await _failure('historyfail:${c.id}');
              }
            } on ProviderError catch (e) {
              failed('writing history: ', e);
              if (!e.transient) {
                for (final c in batch) {
                  await _failure('historyfail:${c.id}');
                }
              }
            }
          }
        }
      }
      return result();
    } on QuotaExhausted catch (e) {
      return result(waitingUntil: e.resetsAt);
    } on _AccountStop {
      return result();
    }
  }

  /// Adds one to a failure counter kept in settings and returns the new count.
  Future<int> _failure(String key) async {
    final n = (int.tryParse(await repo.setting(key) ?? '') ?? 0) + 1;
    await repo.setSetting(key, '$n');
    return n;
  }
}

class _AccountStop implements Exception {}
