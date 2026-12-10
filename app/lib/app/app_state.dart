import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/post.dart';
import '../engine/feed_filler.dart';
import '../engine/quota.dart';
import 'book_importer.dart';
import 'services.dart';

/// A ready post plus what the card shows around it.
class FeedItem {
  const FeedItem({required this.post, required this.bookTitle, required this.conceptName, required this.pages, this.saved = false});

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
  });

  final String id;
  final String title;
  final String status;
  final bool paused;
  final int chapters;
  final int mappedChapters;
  final int concepts;
  final int seen;
}

/// Why the feed is empty (each has its own message).
enum FeedBlock { none, noProvider, noBooks, mapping, waiting }

class AppState extends ChangeNotifier {
  AppState(this.services);

  final AppServices services;

  List<FeedItem> feed = const [];
  List<BookRow> books = const [];
  String quotaLine = '';
  bool hasProvider = false;
  bool filling = false;
  FillResult? lastFill;

  Future<void> refresh() async {
    final repo = services.repo;
    hasProvider = await services.provider() != null;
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
        )
    ];
    final active = {for (final b in rows) if (!b.paused) b.id: b.title};
    final map = await repo.loadMap();
    final saved = await repo.savedPostIds();
    final items = <FeedItem>[];
    for (final p in await repo.readyPosts(kinds: feedKinds, limit: 60)) {
      if (!active.containsKey(p.bookId)) continue;
      items.add(FeedItem(
        post: p,
        bookTitle: active[p.bookId]!,
        conceptName: map.concepts[p.conceptId]?.name ?? '',
        pages: await _pages(p),
        saved: saved.contains(p.id),
      ));
    }
    feed = items;
    quotaLine = await _quotaLine();
    notifyListeners();
  }

  Future<String> _pages(Post p) async {
    final units = {for (final c in p.citations) c.unit}.toList()..sort();
    if (units.isEmpty) return '';
    final first = (await services.repo.unit(p.bookId, units.first))?.label ?? '';
    final last = (await services.repo.unit(p.bookId, units.last))?.label ?? '';
    if (first == last || !first.startsWith('p. ') || !last.startsWith('p. ')) return first;
    return '$first–${last.substring(3)}';
  }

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
    if (feed.isNotEmpty) return FeedBlock.none;
    if (!hasProvider) return FeedBlock.noProvider;
    final active = books.where((b) => !b.paused).toList();
    if (active.isEmpty) return FeedBlock.noBooks;
    if (active.any((b) => b.status != 'ready')) return FeedBlock.mapping;
    final wait = lastFill?.waitingUntil;
    if (wait != null && wait.isAfter(services.now())) return FeedBlock.waiting;
    return FeedBlock.none;
  }

  /// Writes ahead (maps first), then reloads. Safe to call often: overlapping calls are ignored.
  Future<void> fill() async {
    if (filling) return;
    final filler = await services.filler();
    if (filler == null) {
      hasProvider = false;
      notifyListeners();
      return;
    }
    filling = true;
    notifyListeners();
    try {
      lastFill = await filler.fill();
    } finally {
      filling = false;
      await refresh();
    }
  }

  /// Imports a book and starts building its map. Returns a message for the reader on failure.
  Future<String?> addBook(String path) async {
    try {
      await services.importer().importFile(path);
    } on ImportError catch (e) {
      return e.message;
    }
    await refresh();
    unawaited(fill());
    return null;
  }

  Future<void> markSeen(String postId) async {
    await services.repo.markPostSeen(postId);
    await refresh();
  }

  Future<void> toggleSave(String postId) async {
    await services.repo.toggleSaved(postId);
    await refresh();
  }

  Future<void> flag(String postId, String note) async {
    await services.repo.addFlag(postId, note);
    await refresh();
  }

  Future<void> setPaused(String bookId, bool paused) async {
    await services.repo.setPaused(bookId, paused);
    await refresh();
  }
}
