import '../core/concept_map.dart';
import '../core/ordering.dart';
import '../core/post.dart';
import '../data/repository.dart';
import 'book_matcher.dart';
import 'history_writer.dart';
import 'map_builder.dart';
import 'more_writer.dart';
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

/// Follow-up requests in one fill at most: a model that keeps failing the quote check can't eat the day's quota.
const maxMoreRequests = 8;

/// Untaught concepts a new book needs before its first posts are written, and map requests between two
/// rounds of writing after that: posts start within minutes while the rest of the map is built.
const firstConcepts = conceptsPerWrite, mapSlice = 6;

/// Lessons written one by one, by the fast model, when the reader has nothing to read: the first post
/// must not wait for a big answer.
const starterWrites = 2;

/// What a fill is doing right now, for the reader who is waiting.
enum FillStep { reading, linking, writing, more, history }

class FillStage {
  const FillStage(this.step, {this.detail = '', this.others = 0, this.trouble = ''});

  final FillStep step;

  /// The book being read, or the first concept being written about; [others] more are in the same request.
  final String detail;
  final int others;

  /// The last failure of this fill, when nothing has worked since.
  final String trouble;
}

class FillResult {
  const FillResult(
      {this.written = 0,
      this.dropped = 0,
      this.waitingUntil,
      this.mappingBooks = const [],
      this.errors = const [],
      this.keyRejected = false,
      this.billing = false,
      this.reels = 0,
      this.exhausted = false});

  /// Reels written in this run.
  final int reels;

  /// Every ready book has nothing left to write: only another book brings new posts.
  final bool exhausted;

  /// Something failed that may work later (a server down, a bad answer), unlike a refused key.
  bool get retryable => errors.isNotEmpty && !keyRejected && !billing;

  /// The account has no credit left (Claude API): the fill stopped at the first request.
  final bool billing;

  /// The provider refused the key (wrong, revoked or restricted): only the reader can fix that.
  final bool keyRejected;

  /// Feed posts (text / carousel) written in this run.
  final int written;
  final int dropped;

  /// Set when the daily quota ran out; the next fill after this time continues.
  final DateTime? waitingUntil;

  /// Books whose map is still being built (posts come from the part that is done).
  final List<String> mappingBooks;

  /// Non-quota failures, one line each (the fill carries on with other books).
  final List<String> errors;
}

/// Generate ahead (design §5.5): build maps a slice at a time, link books, and keep [target] unseen feed posts and
/// [reelTarget] reels ready, in concept-graph order across active books.
class FeedFiller {
  FeedFiller({required this.provider, required this.prompts, required this.repo, this.target = 20, this.reelTarget = 5, this.moreRounds = 3, this.onProgress, this.onStage})
      : _mapper = MapBuilder(provider: provider, prompts: prompts, repo: repo),
        _matcher = BookMatcher(provider: provider, prompts: prompts, repo: repo),
        _writer = PostWriter(provider: provider, prompts: prompts, repo: repo),
        _more = MoreWriter(provider: provider, prompts: prompts, repo: repo),
        _history = HistoryWriter(provider: provider, prompts: prompts, repo: repo);

  final AiProvider provider;
  final Prompts prompts;
  final Repository repo;
  final int target;
  final int reelTarget;
  final MapBuilder _mapper;
  final BookMatcher _matcher;
  final PostWriter _writer;
  final MoreWriter _more;
  final HistoryWriter _history;

  /// Follow-up rounds per concept (see [moreAngles]); 0 = one lesson each.
  final int moreRounds;

  /// Runs after each chapter mapped and each batch of posts stored, so the screen need not wait for the
  /// whole fill.
  final void Function()? onProgress;

  /// Runs before each request with what it is for.
  final void Function(FillStage stage)? onStage;
  String _trouble = '';
  void _stage(FillStep step, [List<String> about = const []]) => onStage
      ?.call(FillStage(step, detail: about.firstOrNull ?? '', others: about.length > 1 ? about.length - 1 : 0, trouble: _trouble));

  bool _running = false;

  Future<FillResult> fill() async {
    if (_running) return const FillResult();
    _running = true;
    _trouble = '';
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
      _trouble = e.message;
      if (e.account) {
        // Every other request would fail the same way: stop here, before any failure counter moves.
        billing = e.billing;
        keyRejected = !e.billing;
        throw _AccountStop();
      }
    }
    final mapping = <String>[];
    var written = 0, dropped = 0, reelsWritten = 0, exhausted = false;
    void count(List<Post> posts) {
      written += posts.where((p) => feedKinds.contains(p.kind)).length;
      reelsWritten += posts.where((p) => p.kind == PostKind.reel).length;
      if (posts.isNotEmpty) _trouble = '';
      if (posts.isNotEmpty) onProgress?.call();
    }
    DateTime? mapWait;
    FillResult result({DateTime? waitingUntil}) => FillResult(
        written: written,
        dropped: dropped,
        waitingUntil: waitingUntil ?? mapWait,
        mappingBooks: mapping,
        errors: errors,
        keyRejected: keyRejected,
        billing: billing,
        reels: reelsWritten,
        exhausted: exhausted);

    try {
      final rounds = prompts.has(moreTask) ? moreRounds : 0;
      final stuck = <String>{}; // maps that can't go on in this fill
      final failedNow = <String>{}; // concepts whose write failed in this fill
      var ready = <String>{}, teachable = <String>{};
      Future<List<String>> unfinished() async => [
            for (final b in await repo.books())
              if (!b.paused && b.status != 'ready') b.id
          ];
      for (var slice = 0;; slice++) {
        // 1. A slice of the map. The first one stops as soon as a book has something to teach; read again each
        // time, so a book paused or added meanwhile counts. A map waiting for quota stops mapping only.
        var requests = 0;
        for (final id in await unfinished()) {
          if (mapWait != null || stuck.contains(id)) continue;
          if (slice == 0 && await _untaught(id) >= firstConcepts) continue;
          if (slice > 0 && requests >= mapSlice) break;
          final title = await repo.bookTitle(id);
          _stage(FillStep.reading, [title]);
          try {
            final p = await _mapper.buildAll(id, onChapter: () {
              onProgress?.call();
              _stage(FillStep.reading, [title]);
            }, enough: () async {
              requests++;
              return slice == 0 ? await _untaught(id) >= firstConcepts : requests >= mapSlice;
            });
            mapWait = p.waitingUntil;
          } on ProviderError catch (e) {
            stuck.add(id);
            failed('$title: ', e);
          }
        }
        mapping
          ..clear()
          ..addAll(await unfinished());
        final last = mapWait != null || mapping.every(stuck.contains);

        // 2. Link each newly ready book to the others, once.
        final books = await repo.books();
        ready = {for (final b in books) if (b.status == 'ready' && !b.paused) b.id};
        teachable = {for (final b in books) if (!b.paused) b.id};
        for (final id in ready) {
          if (stuck.contains('match:$id') || await repo.setting('matched:$id') != null) continue;
          _stage(FillStep.linking, [books.firstWhere((b) => b.id == id).title]);
          try {
            await _matcher.match(id);
          } on ProviderError catch (e) {
            stuck.add('match:$id');
            failed('matching ${books.firstWhere((b) => b.id == id).title}: ', e);
            if (!e.transient && await _failure('matchfail:$id') >= maxWriteFailures) {
              await repo.setSetting('matched:$id', 'gave up');
            }
          }
        }

        // 3. Write ahead.
        final stock = await repo.countReady(feedKinds), need = target - stock;
        var reels = reelTarget - await repo.countReady(const [PostKind.reel]);
        // Half the stock is new concepts, half is follow-ups on the ones already taught: the map keeps
        // moving, and each idea comes back from other angles.
        final fresh = rounds > 0 && last ? (need / 2).ceil() : need;
        final lessons = fresh > reels ? fresh : reels;
        if (need > 0 || reels > 0) {
          final map = await repo.loadMap();
          final seen = await repo.seenConcepts();
          final taught = {...seen, ...await repo.conceptsWithPosts()};
          final planned = {...taught, ...failedNow, ...await repo.droppedConcepts()};
          final known = {...planned, for (final id in map.concepts.keys) if (map.linkedTo(id).any(planned.contains)) id};
          final next = nextConcepts(map, planned,
              count: lessons, pausedBooks: {for (final b in books) if (!teachable.contains(b.id)) b.id}, alsoKnown: known);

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
          // Nothing to read, and enough to write that it would take a while: start small and fast.
          var starters = stock == 0 && next.length > starterWrites ? starterWrites : 0;
          writing:
          for (final jobs in byBook.values) {
            var i = 0;
            while (i < jobs.length) {
              final fast = starters > 0;
              if (fast) starters--;
              final chunk = jobs.skip(i).take(fast ? 1 : conceptsPerWrite).toList();
              i += chunk.length;
              _stage(FillStep.writing, [for (final j in chunk) j.concept.name]);
              try {
                final r = await _writer.write(chunk, fast: fast);
                count(r.posts);
                dropped += r.dropped.length;
                for (final id in r.dropped) {
                  await repo.markConceptDropped(id);
                }
              } on ProviderError catch (e) {
                failed('writing posts: ', e);
                if (e.transient) break writing; // the server is struggling: no queue of long waits
                for (final j in chunk) {
                  failedNow.add(j.concept.id);
                  if (await _failure('writefail:${j.concept.id}') >= maxWriteFailures) {
                    await repo.markConceptDropped(j.concept.id);
                    dropped++;
                  }
                }
              }
            }
          }
        }

        if (last) break;
      }

      // 3b. Follow-ups fill the rest of the stock. Only now: with the map just begun they would be all about
      // the same few ideas.
      if (rounds > 0) {
        final tried = <String>{};
        for (var n = 0; n < maxMoreRequests; n++) {
          final feedGap = target - await repo.countReady(feedKinds);
          var reelGap = reelTarget - await repo.countReady(const [PostKind.reel]);
          if (feedGap <= 0 && (reelGap <= 0 || n >= 2)) break; // reels alone get two tries, not the day's quota
          final chunk = await _nextMore(teachable, rounds, tried);
          if (chunk.isEmpty) break;
          tried.addAll([for (final (c, _) in chunk) c.id]);
          _stage(FillStep.more, [for (final (c, _) in chunk) c.name]);
          try {
            final jobs = [for (final (c, round) in chunk) MoreJob(concept: c, angles: moreAngles[round], reel: reelGap-- > 0)];
            count(await _more.write(jobs));
            for (final (c, round) in chunk) {
              await repo.setSetting('more:${c.id}', '${round + 1}');
            }
          } on ProviderError catch (e) {
            failed('writing more posts: ', e);
            if (e.transient) break; // the server is struggling: the next fill carries on
            for (final (c, round) in chunk) {
              if (await _failure('morefail:${c.id}:$round') >= maxWriteFailures) await repo.setSetting('more:${c.id}', '${round + 1}');
            }
          }
        }
      }
      if (ready.isNotEmpty && mapping.isEmpty && errors.isEmpty) {
        final map = await repo.loadMap();
        final done = {...await repo.seenConcepts(), ...await repo.conceptsWithPosts(), ...await repo.droppedConcepts()};
        exhausted = !map.concepts.values.any((c) => ready.contains(c.bookId) && !done.contains(c.id)) &&
            (await _nextMore(ready, rounds, const {})).isEmpty;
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
              if (teachable.contains(c.bookId) && taught.contains(c.id) && !done.contains(c.id)) c
          ]..sort((a, b) => a.bookId != b.bookId ? a.bookId.compareTo(b.bookId) : a.firstUnit.compareTo(b.firstUnit));
          final batch = <Concept>[];
          for (final c in todo) {
            if (batch.length >= (want < conceptsPerWrite ? want : conceptsPerWrite)) break;
            // A concept the model keeps skipping is given up, so it can't block history (M7 review I-2).
            if ((int.tryParse(await repo.setting('historyfail:${c.id}') ?? '') ?? 0) >= maxWriteFailures) continue;
            batch.add(c);
          }
          if (batch.isNotEmpty) {
            _stage(FillStep.history, [for (final c in batch) c.name]);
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

  /// Up to [conceptsPerWrite] taught concepts of one book with their next follow-up round: fewest
  /// rounds first, then first taught first.
  Future<List<(Concept, int)>> _nextMore(Set<String> ready, int rounds, Set<String> skip) async {
    if (rounds == 0) return const [];
    final map = await repo.loadMap();
    final done = await repo.settingsUnder('more:');
    final byRound = List.generate(rounds, (_) => <Concept>[]);
    for (final id in await repo.conceptsInTaughtOrder(feedKinds)) {
      final c = map.concepts[id];
      final round = int.tryParse(done[id] ?? '') ?? 0;
      if (c == null || c.units.isEmpty || !ready.contains(c.bookId) || skip.contains(id) || round >= rounds) continue;
      byRound[round].add(c);
    }
    final all = [for (final (r, cs) in byRound.indexed) for (final c in cs) (c, r)];
    if (all.isEmpty) return const [];
    return all.where((x) => x.$1.bookId == all.first.$1.bookId).take(conceptsPerWrite).toList();
  }

  /// Concepts of a book with no posts yet.
  Future<int> _untaught(String bookId) async {
    final map = await repo.loadMap();
    final done = {...await repo.seenConcepts(), ...await repo.conceptsWithPosts(), ...await repo.droppedConcepts()};
    return map.concepts.values.where((c) => c.bookId == bookId && !done.contains(c.id)).length;
  }

  /// Adds one to a failure counter kept in settings and returns the new count.
  Future<int> _failure(String key) async {
    final n = (int.tryParse(await repo.setting(key) ?? '') ?? 0) + 1;
    await repo.setSetting(key, '$n');
    return n;
  }
}

class _AccountStop implements Exception {}
