import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/chapter_names.dart';
import '../core/concept_map.dart';
import '../core/cost.dart';
import '../core/figure_match.dart';
import '../core/map_model.dart';
import '../core/ordering.dart';
import '../core/post.dart';
import '../core/topics.dart';
import '../engine/asker.dart';
import '../engine/feed_filler.dart';
import '../engine/language.dart';
import '../engine/provider.dart';
import '../engine/regenerator.dart';
import '../engine/quota.dart';
import 'book_figures.dart';
import 'book_importer.dart';
import 'fill_lease.dart';
import '../sync/github.dart';
import '../sync/github_config.dart';
import 'library_archive.dart';
import 'narrator.dart';
import 'natural_voice.dart';
import 'picture_maker.dart';
import 'speech_maker.dart';
import 'services.dart';

/// Local time as HH:MM.
String hhmm(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

/// A ready post plus what the card shows around it.
class FeedItem {
  const FeedItem(
      {required this.post,
      required this.bookTitle,
      required this.conceptName,
      required this.pages,
      this.saved = false,
      this.seen = false,
      this.gotIt = false,
      this.others = 0,
      this.answered,
      this.readAt,
      this.nextCheck});
  final bool seen;

  /// The reader tapped "Got it".
  final bool gotIt;

  /// How many other posts this idea's thread holds.
  final int others;

  /// Quick checks: when the idea was read, and (once answered) when it is asked again; null = that was the last time.
  final DateTime? readAt, nextCheck;

  /// Quick checks: the option the reader picked (null until answered).
  final int? answered;

  final Post post;
  final String bookTitle;
  final String conceptName;

  /// "p. 112–115", "p. 110" or an EPUB section label.
  final String pages;
  final bool saved;

  FeedItem copyWith({Post? post, bool? saved, bool? seen, bool? gotIt, int? answered, DateTime? nextCheck}) => FeedItem(
        post: post ?? this.post,
        bookTitle: bookTitle,
        conceptName: conceptName,
        pages: pages,
        saved: saved ?? this.saved,
        seen: seen ?? this.seen,
        gotIt: gotIt ?? this.gotIt,
        others: others,
        answered: answered ?? this.answered,
        readAt: readAt,
        nextCheck: nextCheck ?? this.nextCheck,
      );
}

class BookRow {
  const BookRow({
    required this.id,
    required this.title,
    required this.status,
    required this.paused,
    required this.chapters,
    required this.mappedChapters,
    required this.concepts,
    required this.seen,
    this.units = 0,
  });

  final String id;
  final String title;
  final String status;
  final bool paused;
  final int chapters;
  final int mappedChapters;
  final int concepts;
  final int seen;

  /// Pages or sections (for the Claude cost estimate).
  final int units;
}

/// An idea found in a book that has no post yet: its name and the one-line summary from the map.
class ComingUp {
  const ComingUp({required this.id, required this.name, required this.summary, required this.source});
  final String id;
  final String name;
  final String summary;

  /// "Kafka Guide · p. 12".
  final String source;
}

/// Ideas listed while there is no post at all, and below the last post.
const comingUpAlone = 40, comingUpAfterPosts = 8;

/// Why the feed is empty (each has its own message).
enum FeedBlock { none, noProvider, noBooks, error, mapping, waiting }

/// A pasted key without the spaces, quotes and line breaks copying tends to add.
String cleanKey(String raw) => raw.replaceAll(RegExp('[\\s"\'`]'), '');

class KeyResult {
  const KeyResult({required this.ok, required this.message});
  final bool ok;
  final String message;
}

/// Waits between automatic retries after a failed fill; the last one repeats.
const retryDelays = [Duration(seconds: 30), Duration(minutes: 1), Duration(minutes: 2), Duration(minutes: 5), Duration(minutes: 15)];

/// Failed tries in a row before waiting for the reader to come back instead (about two hours).
const maxAutoRetries = 12;

/// Fewer unread posts / reels than this and the app writes more, while the reader is still reading.
const lowPosts = 15, lowReels = 4;

/// Unread posts / reels kept ready, and the most kept for a reader who scrolls without stopping.
const stockPosts = 20, stockReels = 5, maxStockPosts = 60, maxStockReels = 15;

/// Unread pictures of the books kept ready.
const stockPictures = 15;

/// Design §5.8: dark by default; light swaps it; system follows the phone.
enum ThemeChoice { system, dark, light }


class AppState extends ChangeNotifier {
  AppState(this.services) {
    voice.addListener(notifyListeners);
  }

  final AppServices services;

  /// The natural reel voice (a one-time download).
  late final voice = NaturalVoice(repo: services.repo, dir: services.voiceDir, client: services.httpClient);
  late final IsolateSpeechMaker _maker = IsolateSpeechMaker(model: services.voiceDir, cache: services.speechCache);
  late final Narrator narrator = ReelNarrator(voice: voice, maker: _maker);

  /// At start: the voice, and the first line of the first reel (loading the model takes seconds).
  Future<void> startVoice() async {
    await voice.load();
    final first = reels.firstOrNull?.post;
    if (first != null && first.scenes.isNotEmpty && !reelsMuted) narrator.prepare(first.scenes.first.narration, first.language);
  }

  /// Deletes the voice; the loaded copy goes first.
  Future<void> removeVoice() {
    _maker.close();
    return voice.remove();
  }

  List<FeedItem> feed = const [];
  List<BookRow> books = const [];
  List<FeedItem> reels = const [];

  /// The books' own pictures as posts and guesses, mixed into the feed. The ones made into reels are in [reels].
  /// Apart from [feed], so they never look like lessons in stock.
  List<FeedItem> pictures = const [];
  int pictureStock = stockPictures;

  /// What the next posts will be about, ready the moment a chapter is read (no AI request).
  List<ComingUp> comingUp = const [];

  /// Quick checks due today, spread through the feed. An answered one stays, like an answered poll, until
  /// a pull.
  List<FeedItem> checks = const [];
  final _answers = <String, int>{};
  final _nextChecks = <String, DateTime?>{};

  /// New due checks join at start, on a pull, after an answer and when the app comes back; the feed puts
  /// them below what the reader has reached, so the post being read never moves (M6 review I-3).
  bool _loadChecks = true;

  /// The circles above the feed: every active book's topics, whatever the Map tab is filtered to.
  List<Topic> topics = const [];

  /// Concept → how many posts its thread holds.
  Map<String, int> threadSizes = const {};

  /// Whether the reader has ever used "Got it" (the double-tap hint goes away then).
  bool knowsGotIt = false;

  Topic? topicOf(String conceptId) => topics.where((t) => t.ideas.any((i) => i.id == conceptId)).firstOrNull;

  /// Questions go to the app's own AI service: not in Claude Code mode, which writes elsewhere.
  bool get canAsk => hasProvider && !claudeCode;
  String? _mapKey;

  /// The Map tab's graph and learning path, for all books or [mapBook].
  MapModel? mapModel;
  String? mapBook;
  bool reelsMuted = false;

  /// History mode (design §5.4): history cards join the feed. Setting `history` = '1'.
  bool historyMode = false;

  /// Language of new posts: 'en' or 'ar' (setting `language`). Old posts are never rewritten.
  String language = 'en';

  ThemeChoice themeChoice = ThemeChoice.dark;

  /// First-run flow finished (setting `onboarded` = '1'); null until the first refresh.
  bool? onboarded;
  String quotaLine = '';
  bool hasProvider = false;

  /// Which service writes: 'gemini', 'claude' (API key) or 'claude_code'.
  String provider = 'gemini';

  /// Claude API mode: the picked model id (setting `claude_model`), and this month's spend.
  String? claudeModel;
  String spentLine = '';

  /// Claude API mode: history cards may search the web (billed extra; setting `claude_web_search`).
  bool claudeWebSearch = false;

  /// Claude Code mode (setting `provider` = claude_code): the reader's Claude Code writes, the app syncs.
  bool claudeCode = false;

  /// Claude Code mode: the last sync, or what went wrong.
  String ccStatus = '';
  bool filling = false;

  /// What the running fill is doing, and since when; null when none runs.
  FillStage? stage;
  DateTime? stageSince;
  FillResult? lastFill;

  /// When the app tries again by itself (after a failure, or when the free quota resets); null = not planned.
  DateTime? retryAt;
  Timer? _retryTimer;
  int _failures = 0;

  /// A fill was asked for while one was running (a new book, a new key): run once more after it.
  bool _again = false;
  int _postTarget = stockPosts, _reelTarget = stockReels;
  bool _disposed = false;

  /// Posts that left the screen this session, so a refresh that started earlier can't bring them back.
  final _gone = <String>{};
  final _pageLabels = <String, String>{};

  /// The books' own figures by post; null: looked at, and there is none.
  final figures = <String, PostFigure?>{};
  final _drawnFigures = <String, PostFigure?>{};
  final _figureQueue = <String, FeedItem>{};
  bool _figuresLoaded = false, _findingFigures = false;
  late final BookFigures? _bookFigures = services.figureCutter == null
      ? null
      : BookFigures(repo: services.repo, dir: services.figuresDir, cutter: services.figureCutter!);

  /// The figure under [post]. A post keeps the look it had when it first came on screen, so nothing moves under
  /// the reader: a figure found a moment too late shows after the next pull or start.
  PostFigure? figureOf(Post post) => post.picture != null ? figures[post.id] : _drawnFigures.putIfAbsent(post.id, () => figures[post.id]);

  late final PictureMaker? _pictureMaker =
      _bookFigures == null ? null : PictureMaker(repo: services.repo, figures: _bookFigures, now: services.now);

  /// Whether the books are being looked through for figures and pictures right now.
  @visibleForTesting
  bool get findingPictures => _findingFigures;

  /// Looks for the figures of [items], then makes posts of other pictures: behind everything else, one at a time.
  Future<void> _findFigures(List<FeedItem> items) async {
    if (_bookFigures == null) return;
    for (final f in items) {
      if ((takesFigure(f.post) || f.post.picture != null) && !figures.containsKey(f.post.id)) _figureQueue[f.post.id] = f;
    }
    if (_findingFigures) return;
    _findingFigures = true;
    try {
      while (!_disposed) {
        if (_figureQueue.isNotEmpty) {
          await _findFigure(_figureQueue.remove(_figureQueue.keys.first)!);
        } else if (!await _makePictures()) {
          break;
        }
      }
    } on Object {
      // Pictures are an extra: without them everything else works, and the next refresh tries again.
    } finally {
      _findingFigures = false;
      await services.figureCutter!.close();
    }
  }

  Future<void> _findFigure(FeedItem item) async {
    final id = item.post.id;
    try {
      final path = await bookFile(item.post.bookId);
      if (path == null) return;
      figures[id] = await _bookFigures!.find(item.post, item.conceptName, path, taken: _shownPictures());
      if (figures[id] == null) return;
      item.post.picture == null ? notifyListeners() : await refresh(); // a picture post shows only with its picture
    } on Object {
      figures[id] = null; // no picture this time; nothing was written down, so the next start tries again
    }
  }

  Set<String> _shownPictures() => {for (final f in figures.values) ?f?.path};

  /// What was there when no picture was left, so it is not looked through again until something changes.
  String? _picturesDone;

  /// Fills the stock of pictures. True when it stopped for a figure someone waits for.
  Future<bool> _makePictures() async {
    int unread() => [...pictures, ...reels].where((f) => f.post.kind == PostKind.figure && !f.seen).length;
    final active = {for (final b in books) if (!b.paused) b.id};
    final key = '${threadSizes.length} ${active.join(' ')}';
    var ready = unread();
    if (ready >= pictureStock || key == _picturesDone) return false;
    var made = 0;
    final left = await _pictureMaker!.make(
      first: [for (final f in feed) if (!f.seen) f.post.conceptId],
      books: active,
      file: bookFile,
      taken: _shownPictures,
      goOn: () => !_disposed && _figureQueue.isEmpty && ready < pictureStock,
      onMade: (post, figure) async {
        figures[post.id] = figure;
        ready++;
        if (made++ % 4 == 0) await refresh(); // a reload each time would be too much
      },
    );
    if (made > 0) await refresh();
    if (!left) _picturesDone = key;
    return _figureQueue.isNotEmpty;
  }

  /// The book's own file on this phone, or null when it is gone.
  Future<String?> bookFile(String bookId) async {
    final stored = await services.repo.bookFile(bookId);
    if (stored == null) return null;
    return [stored, p.join(services.booksDir.path, p.basename(stored))].where((f) => File(f).existsSync()).firstOrNull;
  }

  /// How a page is called in the book: "p. 112", "§ Leaders".
  Future<String> pageName(String bookId, int unit) async => place((await services.repo.unit(bookId, unit))?.label ?? '');

  @override
  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    voice.dispose();
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  Future<void> _refreshes = Future.value();

  /// Reloads everything on screen. One at a time, in order: a slow older reload never overwrites a newer one.
  Future<void> refresh() {
    final run = _refreshes.then((_) => _refresh());
    _refreshes = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<void> _refresh() async {
    final repo = services.repo;
    provider = await services.providerName();
    claudeCode = provider == 'claude_code';
    claudeModel = await repo.setting('claude_model');
    claudeWebSearch = await repo.setting('claude_web_search') == '1';
    spentLine = provider == 'claude' ? await _spentLine() : '';
    final unitCounts = await repo.unitCounts();
    hasProvider = claudeCode ? await services.librarySync() != null : await services.provider() != null;
    final rows = await repo.books();
    final progress = await repo.bookProgress();
    books = [
      for (final b in rows)
        BookRow(
          id: b.id,
          title: b.title,
          status: b.status,
          paused: b.paused,
          chapters: progress[b.id]?.chapters ?? 0,
          mappedChapters: progress[b.id]?.mapped ?? 0,
          concepts: progress[b.id]?.concepts ?? 0,
          seen: progress[b.id]?.seen ?? 0,
          units: unitCounts[b.id] ?? 0,
        )
    ];
    final active = {for (final b in rows) if (!b.paused) b.id: b.title};
    final map = await repo.loadMap();
    final saved = await repo.savedPostIds();
    final got = await repo.gotIds();
    final read = await repo.seenTimes();
    final guesses = await repo.settingsUnder('guess:');
    knowsGotIt = got.isNotEmpty;
    if (!_figuresLoaded && _bookFigures != null) {
      _figuresLoaded = true;
      figures.addAll(await _bookFigures.known());
    }
    threadSizes = await repo.threadSizes();
    Future<FeedItem> item(Post p, {bool seen = false}) async => FeedItem(
          post: p,
          bookTitle: active[p.bookId]!,
          conceptName: map.concepts[p.conceptId]?.name ?? '',
          pages: await _pages(p),
          saved: saved.contains(p.id),
          seen: seen,
          gotIt: got.contains(p.id),
          others: _others(p),
          answered: int.tryParse(guesses[p.id] ?? ''),
          readAt: p.kind == PostKind.quiz ? read[p.conceptId] : null,
        );
    // Items already on screen keep their place, seen or not: a post never vanishes while it is
    // being read (or a reel while it is watched). Seen ones leave on a pull or the next start.
    Future<List<FeedItem>> merge(List<FeedItem> shownBefore, List<Post> ready) async {
      final status = await repo.postStatuses(shownBefore.map((f) => f.post.id));
      final items = <FeedItem>[];
      for (final old in shownBefore) {
        final st = status[old.post.id];
        if (!active.containsKey(old.post.bookId) || (st != 'ready' && st != 'seen')) continue;
        // History mode off: unseen history cards go, even on screen (the reader asked for that).
        if (old.post.kind == PostKind.history && !historyMode && st != 'seen') continue;
        items.add(await item(old.post, seen: st == 'seen'));
      }
      final shown = {for (final i in items) i.post.id};
      for (final p in ready) {
        if (active.containsKey(p.bookId) && !shown.contains(p.id)) items.add(await item(p));
      }
      return [for (final i in items) if (!_gone.contains(i.post.id)) i];
    }

    historyMode = await repo.setting('history') == '1';
    language = await postLanguage(repo);
    onboarded = await repo.setting('onboarded') == '1';
    final theme = await repo.setting('theme');
    themeChoice = ThemeChoice.values.where((t) => t.name == theme).firstOrNull ?? ThemeChoice.dark;
    feed = await merge(feed, await repo.readyPosts(kinds: [...feedKinds, if (historyMode) PostKind.history], limit: 60));
    final drawn = _bookFigures == null ? const <Post>[] : await repo.readyPosts(kinds: const [PostKind.figure], limit: 60);
    final shown = drawn.where((p) => figures[p.id] != null);
    pictures = await merge(pictures, [for (final p in shown) if (p.scenes.isEmpty) p]);
    reels = await merge(
        reels,
        [...await repo.readyPosts(kinds: const [PostKind.reel], limit: 30), for (final p in shown) if (p.scenes.isNotEmpty) p]
          ..sort((a, b) => a.createdAt != b.createdAt ? a.createdAt.compareTo(b.createdAt) : a.id.compareTo(b.id)));
    reelsMuted = await repo.setting('reels.muted') == '1';
    await _rebuildMap(map: map, books: rows);
    comingUp = claudeCode ? const [] : await _comingUp(map, active);
    final kept = [
      for (final c in checks)
        if (_answers.containsKey(c.post.id) && active.containsKey(c.post.bookId))
          c.copyWith(answered: _answers[c.post.id], nextCheck: _nextChecks[c.post.id])
    ];
    final keptIds = {for (final c in kept) c.post.id};
    final waiting = [for (final c in checks) if (!keptIds.contains(c.post.id) && active.containsKey(c.post.bookId)) c];
    if (_loadChecks) {
      _loadChecks = false;
      checks = [
        ...kept,
        for (final q in await repo.dueQuizzes(services.now()))
          if (!keptIds.contains(q.id) && active.containsKey(q.bookId)) await item(q),
      ];
    } else {
      checks = [...kept, ...waiting];
    }
    quotaLine = await _quotaLine();
    // Picture posts whose image is not on this phone (the library came from another one).
    final lost = [for (final p in drawn) if (active.containsKey(p.bookId) && !figures.containsKey(p.id)) await item(p)];
    notifyListeners();
    unawaited(_findFigures([...feed, ...lost]));
  }

  Future<List<ComingUp>> _comingUp(ConceptMap map, Map<String, String> active) async {
    final repo = services.repo;
    final done = {...await repo.seenConcepts(), ...await repo.conceptsWithPosts(), ...await repo.droppedConcepts()};
    final next = nextConcepts(map, done,
        count: feed.isEmpty ? comingUpAlone : comingUpAfterPosts,
        pausedBooks: {for (final c in map.concepts.values) if (!active.containsKey(c.bookId)) c.bookId});
    return [
      for (final c in next)
        ComingUp(
          id: c.id,
          name: c.name,
          summary: c.summary,
          source: [
            active[c.bookId]!,
            if (c.units.isNotEmpty) _pageLabels[c.id] ??= place((await repo.unit(c.bookId, c.units.first))?.label ?? ''),
          ].where((s) => s.isNotEmpty).join(' · '),
        )
    ];
  }

  int _others(Post p) => ((threadSizes[p.conceptId] ?? 1) - 1).clamp(0, 999);

  /// Builds the Map tab's model and the topics only when something they show changed (M6 review I-4).
  Future<void> _rebuildMap({ConceptMap? map, List<({String id, String title, String status, bool paused})>? books}) async {
    final repo = services.repo;
    map ??= await repo.loadMap();
    books ??= await repo.books();
    if (map.concepts.isEmpty) {
      mapModel = null;
      topics = const [];
      _mapKey = null;
      return;
    }
    final seen = await repo.seenConcepts();
    final passed = await repo.passedConcepts();
    final dropped = await repo.droppedConcepts();
    final paused = {for (final b in books) if (b.paused) b.id};
    final book = books.any((b) => b.id == mapBook) ? mapBook : null;
    final edges = map.prereqs.values.fold(0, (a, s) => a + s.length);
    final links = map.links.values.fold(0, (a, s) => a + s.length);
    final key = [map.concepts.length, edges, links, seen.length, passed.length, dropped.length, book, paused.toList()..sort()]
        .join('|');
    if (key == _mapKey && mapModel != null) return;
    _mapKey = key;
    final chapterOf = await repo.conceptChapters(), chapterTitles = await repo.chapterTitles();
    topics = buildTopics(
      map: map,
      seen: seen,
      passed: passed,
      chapterOf: chapterOf,
      chapterTitles: chapterTitles,
      bookTitles: {for (final b in books) if (!b.paused) b.id: b.title},
    );
    mapModel = MapModel.build(
      map: map,
      seen: seen,
      passed: passed,
      chapterOf: chapterOf,
      chapterTitles: chapterTitles,
      book: book,
      pausedBooks: paused,
      dropped: dropped,
    );
  }

  Future<String> _pages(Post p) async => _pageLabels[p.id] ??= await _pageLabel(p);

  Future<String> _pageLabel(Post p) async {
    final units = p.picture != null ? [p.picture!.unit] : ({for (final c in p.citations) c.unit}.toList()..sort());
    if (units.isEmpty) return '';
    final first = (await services.repo.unit(p.bookId, units.first))?.label ?? '';
    final last = (await services.repo.unit(p.bookId, units.last))?.label ?? '';
    if (first == last || !first.startsWith('p. ') || !last.startsWith('p. ')) return place(first);
    return '$first–${last.substring(3)}';
  }

  /// "≈ $1.50 spent this month": this month's Claude usage at each model's price.
  Future<String> _spentLine() async {
    final n = services.now().toUtc();
    final month = '${n.year}-${n.month.toString().padLeft(2, '0')}';
    var total = 0.0;
    for (final e in services.models.claudeModels.entries) {
      final u = await services.repo.usage('claude', e.key, month);
      total += dollars(u.inputTokens, u.outputTokens, e.value.inPerM, e.value.outPerM);
    }
    return '≈ ${money(total)} spent this month';
  }

  /// Claude API mode, a book still being read: "≈ $2.22 to read with Sonnet 5.5"; empty otherwise.
  String bookCostLine(BookRow b) {
    final m = services.models.claudeModels[claudeModel];
    if (provider != 'claude' || m == null || b.status == 'ready' || b.units == 0) return '';
    return '≈ ${money(estimateBook(b.units, m.inPerM, m.outPerM))} to read with ${m.name}';
  }

  /// The picked Claude model's display name ("Sonnet 5.5"), or ''.
  String get claudeModelName => services.models.claudeModels[claudeModel]?.name ?? '';

  Future<String> _quotaLine() async {
    if (await services.providerName() != 'gemini') return '';
    final window = windowKey(services.now());
    var used = 0, limit = 0;
    for (final e in services.models.geminiDaily.entries) {
      used += (await services.repo.usage('gemini', e.key, window)).requests;
      limit += e.value;
    }
    return 'Today $used / $limit free requests';
  }

  FeedBlock get block {
    if (feed.isNotEmpty || checks.isNotEmpty || pictures.isNotEmpty) return FeedBlock.none;
    if (!hasProvider) return FeedBlock.noProvider;
    final active = books.where((b) => !b.paused).toList();
    if (active.isEmpty) return FeedBlock.noBooks;
    final last = lastFill;
    if (last != null && last.written == 0 && (last.keyRejected || last.errors.isNotEmpty)) return FeedBlock.error;
    if (active.any((b) => b.status != 'ready')) return FeedBlock.mapping;
    final wait = lastFill?.waitingUntil;
    if (wait != null && wait.isAfter(services.now())) return FeedBlock.waiting;
    return FeedBlock.none;
  }

  /// Writes ahead (maps first), then reloads. Safe to call often: overlapping calls are ignored,
  /// in this isolate by [filling] (set before the first await) and across isolates by [FillLease].
  /// Never throws: a failure becomes [lastFill]'s errors and the feed's error message, and the app tries
  /// again by itself (see [_planNext]).
  Future<void> fill() async {
    if (_disposed) return;
    if (filling) {
      _again = true;
      return;
    }
    filling = true;
    _again = false;
    _retryTimer?.cancel();
    retryAt = null;
    final before = lastFill;
    var busy = false;
    notifyListeners();
    try {
      if (claudeCode || await services.providerName() == 'claude_code') {
        await _sync();
        return;
      }
      final filler = await services.filler(target: _postTarget, reelTarget: _reelTarget, onProgress: _showProgress, onStage: _showStage);
      if (filler == null) {
        hasProvider = false;
        return;
      }
      final lease = FillLease(services.repo);
      if (!await lease.acquire('ui', services.now())) {
        busy = true; // the background job is filling
        return;
      }
      try {
        lastFill = await filler.fill();
      } finally {
        await lease.release('ui');
      }
    } on Object catch (e) {
      lastFill = FillResult(errors: ['Unexpected error (${e.runtimeType})']);
    } finally {
      filling = false;
      stage = null;
      stageSince = null;
      _postTarget = stockPosts;
      _reelTarget = stockReels;
      _planNext(ran: !identical(before, lastFill), busy: busy);
      try {
        await refresh();
      } on Object {
        notifyListeners();
      }
      _carryOn();
    }
  }

  /// After a fill: sets the timer for the next automatic one, when something is worth waiting for.
  void _planNext({required bool ran, required bool busy}) {
    if (_disposed) return;
    final last = lastFill;
    if (busy) return _retryIn(const Duration(minutes: 1));
    if (!ran || last == null) return;
    if (last.written > 0 || !last.retryable) _failures = 0;
    if (last.retryable) {
      if (_failures >= maxAutoRetries) return;
      final i = _failures++;
      return _retryIn(retryDelays[i < retryDelays.length ? i : retryDelays.length - 1]);
    }
    final reset = last.waitingUntil;
    if (reset != null && reset.isAfter(services.now())) _retryIn(reset.difference(services.now()) + const Duration(minutes: 1));
  }

  void _retryIn(Duration d) {
    retryAt = services.now().add(d);
    _retryTimer = Timer(d, () => unawaited(fill()));
  }

  /// Another fill at once when one was asked for meanwhile, or when this one wrote something and the
  /// stock is still low.
  void _carryOn() {
    if (_disposed || filling || claudeCode || !hasProvider) return;
    final last = lastFill;
    if (last == null || last.keyRejected || last.billing || last.retryable) return;
    if (_again || (last.written + last.reels > 0 && last.waitingUntil == null && !last.exhausted && _low)) unawaited(fill());
  }

  void _showStage(FillStage s) {
    stage = s;
    stageSince = services.now();
    notifyListeners();
  }

  bool _progressQueued = false;

  /// Shows what a running fill has stored so far.
  void _showProgress() {
    if (_progressQueued) return;
    _progressQueued = true;
    unawaited(Future(() {
      _progressQueued = false;
      return refresh();
    }).catchError((Object _) {}));
  }

  /// What the AI wrote and nobody has read yet.
  int _unread(List<FeedItem> items) => items.where((f) => !f.seen && f.post.kind != PostKind.figure).length;
  bool get _low => _unread(feed) < lowPosts || _unread(reels) < lowReels;

  /// Whether writing more now could help: not while a retry is waiting for a server that just failed, not
  /// with a refused key, not when the books have nothing left.
  bool get _canWriteMore {
    if (_disposed || filling || claudeCode || !hasProvider) return false;
    final last = lastFill;
    if (last == null) return true;
    if (last.keyRejected || last.billing || last.exhausted) return false;
    return retryAt == null || last.written > 0;
  }

  void _topUp() {
    if (_canWriteMore && _low) unawaited(fill());
  }

  /// The reader is close to the last post (or reel). Skimmed posts don't count as read, so the usual
  /// stock can look full: write further ahead.
  void nearEnd({bool reels = false}) {
    if (!_canWriteMore) return;
    final unread = _unread(reels ? this.reels : feed);
    if (unread >= (reels ? maxStockReels : maxStockPosts)) return;
    if (reels) {
      _reelTarget = (unread + stockReels).clamp(stockReels, maxStockReels);
    } else {
      _postTarget = (unread + stockPosts).clamp(stockPosts, maxStockPosts);
    }
    unawaited(fill());
  }

  /// Claude Code mode's fill: push the book text and state, pull what Claude Code wrote.
  Future<void> _sync() async {
    final sync = await services.librarySync();
    if (sync == null) {
      hasProvider = false;
      return;
    }
    final lease = FillLease(services.repo);
    if (!await lease.acquire('ui', services.now())) return;
    try {
      await sync.push();
      final r = await sync.pull();
      final parts = [
        'Synced ${hhmm(services.now())}',
        if (r.imported > 0) '${r.imported} new post${r.imported == 1 ? '' : 's'}',
        if (r.rejected > 0) '${r.rejected} sent back (quote not on the page)',
        if (r.errors.isNotEmpty) '${r.errors.length} file${r.errors.length == 1 ? '' : 's'} skipped',
      ];
      ccStatus = parts.join(' · ');
      lastFill = FillResult(written: r.imported);
    } on GitHubError catch (e) {
      ccStatus = e.message;
      if (e.unauthorized) {
        await services.keys.write('github', null);
        hasProvider = false;
      } else {
        lastFill = FillResult(errors: [e.message]);
      }
    } finally {
      await lease.release('ui');
    }
  }

  /// Claude Code mode, step 1: a code for the reader to type on github.com.
  Future<DeviceCode> startGitHubSignIn() => startDeviceFlow(services.githubClientId, client: services.httpClient);

  /// Step 2: waits for approval, creates the private library repo from the template, switches to
  /// Claude Code mode and runs the first sync. Returns null on success, else one line for the reader.
  Future<String?> finishGitHubSignIn(DeviceCode code, {Future<void> Function(Duration)? wait}) async {
    try {
      final token = await pollDeviceFlow(services.githubClientId, code, client: services.httpClient, wait: wait);
      final owner = await GitHubRepo.viewer(token, client: services.httpClient);
      final remote = GitHubRepo(token: token, owner: owner, name: libraryRepoName, client: services.httpClient);
      final made = await remote.createPrivate();
      final template = await services.loadTemplate();
      await remote.commitFiles({for (final e in template.entries) e.key: utf8.encode(e.value)}, 'IntBook library template', branch: made.branch);
      final repo = services.repo;
      if (made.created || await repo.setting('cc:owner') != owner) {
        // A new (or another account's) repo has none of the books, maps or state: send everything again.
        await repo.db.delete('settings', where: "key LIKE 'cc:pushed:%' OR key LIKE 'cc:map:%' OR key LIKE 'cc:head:%' OR key = 'cc:state'");
      }
      await services.keys.write('github', token);
      await repo.setSetting('cc:owner', owner);
      await repo.setSetting('cc:branch', made.branch);
      await repo.setSetting('provider', 'claude_code');
    } on GitHubError catch (e) {
      return e.message;
    } on Object {
      return "Couldn't set up the library on GitHub. Try again.";
    }
    ccStatus = '';
    await refresh();
    unawaited(fill());
    return null;
  }

  /// Back to Gemini (the GitHub sign-in and the repo stay, for later).
  Future<void> useGemini() => chooseProvider('gemini');

  /// Writes with 'gemini' or 'claude' from now on; each keeps its own key, so switching back needs no
  /// new key. With no key yet, hasProvider is false and Settings shows that service's key setup.
  Future<void> chooseProvider(String name) async {
    await services.repo.setSetting('provider', name);
    await refresh();
  }

  Future<void> setClaudeModel(String model) async {
    await services.repo.setSetting('claude_model', model);
    await refresh();
  }

  Future<void> setClaudeWebSearch(bool on) async {
    await services.repo.setSetting('claude_web_search', on ? '1' : '0');
    claudeWebSearch = on;
    notifyListeners();
  }

  /// What the reader sees when the last fill failed.
  String get errorText {
    final last = lastFill;
    if (last == null) return '';
    if (last.billing) return 'Your Anthropic credit balance is too low. Add credit in the Claude Console.';
    if (last.keyRejected) return '${provider == 'claude' ? 'Claude' : 'Gemini'} refused the API key. Check it in Library › Settings.';
    if (last.errors.isEmpty) return '';
    final first = last.errors.first.replaceFirst(RegExp(r'ProviderError\([^)]*\): '), '');
    final next = retryAt == null ? 'Pull down to try again.' : 'Next try at ${hhmm(retryAt!)}.';
    return 'The last update failed: ${first.length > 140 ? '${first.substring(0, 140)}…' : first}. $next';
  }

  /// Imports a book and starts building its map. Returns a message for the reader on failure.
  Future<String?> addBook(String path) async {
    try {
      await services.importer().importFile(path);
    } on ImportError catch (e) {
      return e.message;
    } on Object {
      return 'This book could not be added.';
    }
    await refresh();
    unawaited(fill());
    return null;
  }

  /// "Got it": seen, and marked like a liked post, which stays where it is. [on] false takes the mark back.
  Future<void> setGotIt(String postId, bool on) async {
    // Shown at once: a tap that waits for the database feels broken.
    List<FeedItem> mark(List<FeedItem> list) => [for (final f in list) f.post.id == postId ? f.copyWith(gotIt: on, seen: on ? true : null) : f];
    feed = mark(feed);
    reels = mark(reels);
    pictures = mark(pictures);
    notifyListeners();
    await services.repo.setGotIt(postId, on);
    if (on) await services.repo.markPostSeen(postId, at: services.now());
    await refresh();
    if (on) _topUp();
  }

  /// Pull to refresh: seen posts and answered checks leave, and what is ready joins. Writing ahead goes on
  /// behind it, since it can take many minutes; only a sync with Claude Code, which is short and is what the
  /// reader pulled for, is waited for.
  Future<void> pull() async {
    _gone.addAll([for (final f in [...feed, ...pictures]) if (f.seen) f.post.id]);
    feed = [for (final f in feed) if (!f.seen) f];
    pictures = [for (final f in pictures) if (!f.seen) f];
    checks = [for (final c in checks) if (c.answered == null) c];
    _answers.clear();
    _nextChecks.clear();
    _drawnFigures.clear();
    _loadChecks = true;
    final writing = fill();
    if (claudeCode) await writing;
    await refresh();
  }

  Future<void> markSeen(String postId) async {
    await services.repo.markPostSeen(postId, at: services.now());
    await refresh();
    _topUp();
  }

  Future<void> toggleSave(String postId) async {
    await services.repo.toggleSaved(postId, at: services.now());
    await refresh();
  }

  /// The Saved list (paused books included: a bookmark is the reader's own).
  Future<List<FeedItem>> savedItems() async {
    return _items(await services.repo.savedPosts());
  }

  /// Everything written about one idea, its lesson first.
  Future<List<FeedItem>> thread(String conceptId) async => _items(await services.repo.threadPosts(conceptId));

  Future<List<FeedItem>> _items(List<Post> posts) async {
    final repo = services.repo;
    final titles = {for (final b in await repo.books()) b.id: b.title};
    final map = await repo.loadMap();
    final statuses = await repo.postStatuses(posts.map((p) => p.id));
    final saved = await repo.savedPostIds(), got = await repo.gotIds(), guesses = await repo.settingsUnder('guess:');
    final items = [
      for (final p in posts)
        if (titles.containsKey(p.bookId))
          FeedItem(
            post: p,
            bookTitle: titles[p.bookId]!,
            conceptName: map.concepts[p.conceptId]?.name ?? '',
            pages: await _pages(p),
            saved: saved.contains(p.id),
            seen: statuses[p.id] == 'seen',
            gotIt: got.contains(p.id),
            others: _others(p),
            answered: int.tryParse(guesses[p.id] ?? ''),
          )
    ];
    unawaited(_findFigures(items));
    return items;
  }

  /// Puts a reel that is not in the Reels tab (an old one, from Saved or a thread) in its list, so it can play.
  void showReel(FeedItem item) {
    if (reels.any((r) => r.post.id == item.post.id)) return;
    reels = [...reels, item];
    notifyListeners();
  }

  /// Asks the book a question about one of its ideas (one AI request). The answer joins the idea's thread.
  Future<AskResult> ask(String conceptId, String question) async {
    final provider = await services.provider();
    final concept = (await services.repo.loadMap()).concepts[conceptId];
    if (provider == null || concept == null) return const AskResult(message: 'Set up an AI key in Library › Settings first.');
    final r = await Asker(provider: provider, prompts: services.prompts, repo: services.repo, now: services.now).ask(concept, question);
    await refresh();
    return r;
  }

  /// Takes an answer out of its thread.
  Future<void> removeAnswer(String postId) async {
    await services.repo.dropPost(postId);
    await refresh();
  }

  /// "What does this picture show?" was answered; only the first answer counts. It is no quick check: knowing a
  /// caption again doesn't show that the idea stuck.
  Future<void> answerGuess(String postId, int option) async {
    final repo = services.repo;
    if (await repo.setting('guess:$postId') != null) return;
    await repo.setSetting('guess:$postId', '$option');
    await markSeen(postId);
  }

  /// Takes a picture of a book out of the app for good.
  Future<void> hidePicture(String postId) async {
    await services.repo.dropPost(postId);
    await refresh();
  }

  /// "⚠ This is wrong": saves the note and, with an AI service, rewrites the post from its pages.
  /// The rewrite takes the old card's place. Returns one line for the reader.
  Future<String> flag(String postId, String note) async {
    // Taken before any await: a second flag while the rewrite runs saves its note only (M7 review I-3).
    final first = _rewriting.add(postId);
    await services.repo.addFlag(postId, note);
    if (!first) return 'Already rewriting this post. Your note is saved.';
    try {
      return await _rewrite(postId, note);
    } finally {
      _rewriting.remove(postId);
    }
  }

  final _rewriting = <String>{};

  Future<String> _rewrite(String postId, String note) async {
    final provider = await services.provider();
    if (provider == null) {
      await refresh();
      return noteSavedMessage;
    }
    final r = await Regenerator(provider: provider, prompts: services.prompts, repo: services.repo, now: services.now).regenerate(postId, note);
    final made = r.post;
    if (made != null) {
      List<FeedItem> swap(List<FeedItem> list) => [
            for (final f in list)
              f.post.id == postId ? f.copyWith(post: made, seen: false, gotIt: false) : f
          ];
      feed = swap(feed);
      reels = swap(reels);
      checks = swap(checks);
    }
    await refresh();
    return r.message;
  }

  /// Answers a quick check: moves its Leitner box (passed when correct) and keeps the card with its result.
  Future<void> answer(String postId, int option) async {
    final c = checks.where((c) => c.post.id == postId).firstOrNull;
    if (c == null || c.post.quiz == null || _answers.containsKey(postId)) return;
    // Taken before any await: a second tap finds the answer already recorded (M6 review I-1).
    _answers[postId] = option;
    checks = [
      for (final x in checks)
        x.post.id == postId ? x.copyWith(answered: option) : x
    ];
    notifyListeners();
    _nextChecks[postId] = await services.repo.recordAnswer(c.post.conceptId, option == c.post.quiz!.answer, services.now());
    _loadChecks = true; // the next one due may join
    await refresh();
  }

  /// The app came back to the foreground: a natural break, so newly due checks may join.
  /// Timers sleep with the phone, so a retry that is due (or was waiting for a server) runs now.
  Future<void> resumed() async {
    _loadChecks = true;
    await refresh();
    if (claudeCode || !hasProvider) return;
    final due = retryAt != null && !retryAt!.isAfter(services.now());
    if (due || (lastFill?.retryable ?? false)) {
      _failures = 0;
      unawaited(fill());
    } else {
      _topUp();
    }
  }

  /// Re-filters the map only (no feed reload).
  Future<void> setMapBook(String? bookId) async {
    mapBook = bookId;
    await _rebuildMap();
    notifyListeners();
  }

  /// Checks [raw] with a zero-token call and saves it only when the provider accepts it.
  /// Checks a key with its service (no tokens spent) and saves it. Claude needs a [model] picked.
  Future<KeyResult> saveKey(String provider, String raw, {String? model, bool webSearch = false}) async {
    final key = cleanKey(raw);
    final claude = provider == 'claude';
    if (claude && model == null) return const KeyResult(ok: false, message: 'Pick a model first.');
    if (key.isEmpty) return const KeyResult(ok: false, message: 'Paste your key first.');
    final who = claude ? 'Anthropic' : 'Google';
    final bool accepted;
    try {
      accepted = await (claude ? services.claudeFor(key, model!).validateKey() : services.geminiFor(key).validateKey());
    } on ProviderError catch (e) {
      return KeyResult(
          ok: false,
          message: e.transient ? "Couldn't reach $who. Check the connection and try again." : '$who could not check the key right now. Try again in a minute.');
    }
    if (!accepted) {
      return KeyResult(
          ok: false, message: claude ? 'Anthropic did not accept this key. Copy it again from the Claude Console.' : 'Google did not accept this key. Copy it again from AI Studio.');
    }
    await services.keys.write(provider, key);
    if (claude) {
      await services.repo.setSetting('claude_model', model!);
      await services.repo.setSetting('claude_web_search', webSearch ? '1' : '0');
    }
    await services.repo.setSetting('provider', provider);
    await refresh();
    unawaited(fill());
    return const KeyResult(ok: true, message: 'Key saved.');
  }

  Future<void> removeKey(String provider) async {
    await services.keys.write(provider, null);
    await refresh();
  }

  /// The library as one archive (no keys).
  Future<Uint8List> exportBytes() => exportArchive(services.repo, now: services.now());

  /// Replaces the library with an archive's; returns one line for the reader.
  Future<String> importBytes(List<int> bytes) async {
    var stopped = false;
    try {
      await importArchive(services.repo, services.booksDir, bytes);
    } on ArchiveError catch (e) {
      return e.message; // nothing changed
    } on Object {
      stopped = true; // unexpected: the library may have changed, so reload below either way
    }
    // Nothing on screen belongs to the old library any more.
    feed = [];
    reels = [];
    pictures = [];
    checks = [];
    _picturesDone = null;
    _pictureMaker?.forget();
    _answers.clear();
    _nextChecks.clear();
    _gone.clear();
    _pageLabels.clear();
    figures.clear();
    _drawnFigures.clear();
    _figureQueue.clear();
    _figuresLoaded = false;
    _loadChecks = true;
    _mapKey = null;
    mapBook = null;
    await refresh();
    unawaited(fill());
    return stopped ? "The import didn't finish. Check your library." : 'Library imported.';
  }

  Future<void> finishOnboarding() async {
    await services.repo.setSetting('onboarded', '1');
    onboarded = true;
    notifyListeners();
  }

  Future<void> setTheme(ThemeChoice choice) async {
    themeChoice = choice;
    await services.repo.setSetting('theme', choice.name);
    notifyListeners();
  }

  Future<void> setLanguage(String code) async {
    language = code == 'ar' ? 'ar' : 'en';
    await services.repo.setSetting('language', language);
    notifyListeners();
  }

  Future<void> setHistoryMode(bool on) async {
    await services.repo.setSetting('history', on ? '1' : '0');
    historyMode = on;
    await refresh();
    if (on) unawaited(fill());
  }

  Future<void> setReelsMuted(bool muted) async {
    await services.repo.setSetting('reels.muted', muted ? '1' : '0');
    reelsMuted = muted;
    notifyListeners();
  }

  Future<void> setPaused(String bookId, bool paused) async {
    await services.repo.setPaused(bookId, paused);
    await refresh();
    if (!paused && hasProvider && !claudeCode) unawaited(fill());
  }
}
