import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/concept_map.dart';
import '../core/cost.dart';
import '../core/map_model.dart';
import '../core/post.dart';
import '../engine/feed_filler.dart';
import '../engine/language.dart';
import '../engine/provider.dart';
import '../engine/regenerator.dart';
import '../engine/quota.dart';
import 'book_importer.dart';
import 'fill_lease.dart';
import '../sync/github.dart';
import '../sync/github_config.dart';
import 'library_archive.dart';
import 'services.dart';

/// A ready post plus what the card shows around it.
/// Local time as HH:MM.
String hhmm(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

class FeedItem {
  const FeedItem(
      {required this.post, required this.bookTitle, required this.conceptName, required this.pages, this.saved = false, this.seen = false, this.answered});
  final bool seen;

  /// Quick checks: the option the reader picked (null until answered).
  final int? answered;

  final Post post;
  final String bookTitle;
  final String conceptName;

  /// "p. 112–115", "p. 110" or an EPUB section label.
  final String pages;
  final bool saved;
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

/// Why the feed is empty (each has its own message).
enum FeedBlock { none, noProvider, noBooks, error, mapping, waiting }

/// A pasted key without the spaces, quotes and line breaks copying tends to add.
String cleanKey(String raw) => raw.replaceAll(RegExp('[\\s"\'`]'), '');

class KeyResult {
  const KeyResult({required this.ok, required this.message});
  final bool ok;
  final String message;
}

/// Design §5.8: dark by default; light swaps it; system follows the phone.
enum ThemeChoice { system, dark, light }


class AppState extends ChangeNotifier {
  AppState(this.services);

  final AppServices services;

  List<FeedItem> feed = const [];
  List<BookRow> books = const [];
  List<FeedItem> reels = const [];

  /// Quick checks due today, shown above the posts. An answered one stays (with its result) until
  /// Continue.
  List<FeedItem> checks = const [];
  final _answers = <String, int>{};

  /// New due checks join only at start, on a pull, or after Continue — never mid-scroll, where a
  /// card inserted at the top would push the post being read down (M6 review I-3).
  bool _loadChecks = true;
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
  FillResult? lastFill;

  Future<void> refresh() async {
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
    Future<FeedItem> item(Post p, {bool seen = false}) async => FeedItem(
          post: p,
          bookTitle: active[p.bookId]!,
          conceptName: map.concepts[p.conceptId]?.name ?? '',
          pages: await _pages(p),
          saved: saved.contains(p.id),
          seen: seen,
        );
    // Items already on screen keep their place, seen or not: a post never vanishes while it is
    // being read (or a reel while it is watched). Seen ones leave on "Got it", a pull, or the next start.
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
      return items;
    }

    historyMode = await repo.setting('history') == '1';
    language = await postLanguage(repo);
    onboarded = await repo.setting('onboarded') == '1';
    final theme = await repo.setting('theme');
    themeChoice = ThemeChoice.values.where((t) => t.name == theme).firstOrNull ?? ThemeChoice.dark;
    feed = await merge(feed, await repo.readyPosts(kinds: [...feedKinds, if (historyMode) PostKind.history], limit: 60));
    reels = await merge(reels, await repo.readyPosts(kinds: const [PostKind.reel], limit: 30));
    reelsMuted = await repo.setting('reels.muted') == '1';
    await _rebuildMap(map: map, books: rows);
    final kept = [
      for (final c in checks)
        if (_answers.containsKey(c.post.id) && active.containsKey(c.post.bookId))
          FeedItem(post: c.post, bookTitle: c.bookTitle, conceptName: c.conceptName, pages: c.pages, answered: _answers[c.post.id])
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
    notifyListeners();
  }

  /// Builds the Map tab's model only when something it shows changed (M6 review I-4).
  Future<void> _rebuildMap({ConceptMap? map, List<({String id, String title, String status, bool paused})>? books}) async {
    final repo = services.repo;
    map ??= await repo.loadMap();
    books ??= await repo.books();
    if (map.concepts.isEmpty) {
      mapModel = null;
      _mapKey = null;
      return;
    }
    final seen = await repo.seenConcepts();
    final passed = await repo.passedConcepts();
    final dropped = await repo.droppedConcepts();
    final paused = {for (final b in books) if (b.paused) b.id};
    final notReady = {for (final b in books) if (b.status != 'ready') b.id};
    final book = books.any((b) => b.id == mapBook) ? mapBook : null;
    final edges = map.prereqs.values.fold(0, (a, s) => a + s.length);
    final links = map.links.values.fold(0, (a, s) => a + s.length);
    final key = [map.concepts.length, edges, links, seen.length, passed.length, dropped.length, book, paused.toList()..sort(), notReady.toList()..sort()]
        .join('|');
    if (key == _mapKey && mapModel != null) return;
    _mapKey = key;
    mapModel = MapModel.build(
      map: map,
      seen: seen,
      passed: passed,
      chapterOf: await repo.conceptChapters(),
      chapterTitles: await repo.chapterTitles(),
      book: book,
      pausedBooks: paused,
      dropped: dropped,
      notReadyBooks: notReady,
    );
  }

  Future<String> _pages(Post p) async {
    final units = {for (final c in p.citations) c.unit}.toList()..sort();
    if (units.isEmpty) return '';
    final first = (await services.repo.unit(p.bookId, units.first))?.label ?? '';
    final last = (await services.repo.unit(p.bookId, units.last))?.label ?? '';
    if (first == last || !first.startsWith('p. ') || !last.startsWith('p. ')) return first;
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
    if (feed.isNotEmpty || checks.isNotEmpty) return FeedBlock.none;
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
  /// Never throws: a failure becomes [lastFill]'s errors and the feed's error message.
  Future<void> fill() async {
    if (filling) return;
    filling = true;
    notifyListeners();
    try {
      if (claudeCode || await services.providerName() == 'claude_code') {
        await _sync();
        return;
      }
      final filler = await services.filler();
      if (filler == null) {
        hasProvider = false;
        return;
      }
      final lease = FillLease(services.repo);
      if (!await lease.acquire('ui', services.now())) return; // the background job is filling
      try {
        lastFill = await filler.fill();
      } finally {
        await lease.release('ui');
      }
    } on Object catch (e) {
      lastFill = FillResult(errors: ['Unexpected error (${e.runtimeType})']);
    } finally {
      filling = false;
      try {
        await refresh();
      } on Object {
        notifyListeners();
      }
    }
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
    final first = last.errors.first;
    return 'The last update failed: ${first.length > 140 ? '${first.substring(0, 140)}…' : first}. Pull down to try again.';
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

  /// "Got it": seen, and off the screen.
  Future<void> dismiss(String postId) async {
    await services.repo.markPostSeen(postId, at: services.now());
    feed = [for (final f in feed) if (f.post.id != postId) f];
    await refresh();
  }

  /// Pull to refresh: seen posts leave, then write ahead.
  Future<void> pull() async {
    feed = [for (final f in feed) if (!f.seen) f];
    _loadChecks = true;
    await fill();
  }

  Future<void> markSeen(String postId) async {
    await services.repo.markPostSeen(postId, at: services.now());
    await refresh();
  }

  Future<void> toggleSave(String postId) async {
    await services.repo.toggleSaved(postId, at: services.now());
    await refresh();
  }

  /// The Saved list (paused books included: a bookmark is the reader's own).
  Future<List<FeedItem>> savedItems() async {
    final repo = services.repo;
    final titles = {for (final b in await repo.books()) b.id: b.title};
    final map = await repo.loadMap();
    final statuses = <String, String>{};
    final posts = await repo.savedPosts();
    statuses.addAll(await repo.postStatuses(posts.map((p) => p.id)));
    return [
      for (final p in posts)
        if (titles.containsKey(p.bookId))
          FeedItem(
            post: p,
            bookTitle: titles[p.bookId]!,
            conceptName: map.concepts[p.conceptId]?.name ?? '',
            pages: await _pages(p),
            saved: true,
            seen: statuses[p.id] == 'seen',
          )
    ];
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
              f.post.id == postId ? FeedItem(post: made, bookTitle: f.bookTitle, conceptName: f.conceptName, pages: f.pages, saved: f.saved) : f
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
        x.post.id == postId ? FeedItem(post: x.post, bookTitle: x.bookTitle, conceptName: x.conceptName, pages: x.pages, answered: option) : x
    ];
    notifyListeners();
    await services.repo.recordAnswer(c.post.conceptId, option == c.post.quiz!.answer, services.now());
    await refresh();
  }

  /// "Continue" after a check.
  Future<void> dismissCheck(String postId) async {
    _answers.remove(postId);
    _loadChecks = true;
    checks = [for (final c in checks) if (c.post.id != postId) c];
    await refresh();
  }

  /// The app came back to the foreground: a natural break, so newly due checks may join.
  Future<void> resumed() {
    _loadChecks = true;
    return refresh();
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
    checks = [];
    _answers.clear();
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
  }
}
