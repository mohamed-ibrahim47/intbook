import 'package:flutter/material.dart';

import '../app/app_state.dart';
import 'app_scope.dart';
import 'feed_mix.dart';
import 'fill_status.dart';
import 'logo.dart';
import 'picture_card.dart';
import 'post_card.dart';
import 'quiz_card.dart';
import 'reel_card.dart';
import 'saved_screen.dart';
import 'topic_rings.dart';

/// The Feed tab: circles, then posts mixed with quick checks, reels and progress (see [FeedMix]).
class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  final _mix = FeedMix();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final posts = {for (final f in state.feed) f.post.id: f};
    final checks = {for (final c in state.checks) c.post.id: c};
    final reels = {for (final r in state.reels) r.post.id: r};
    final pictures = {for (final f in state.pictures) f.post.id: f};
    final ideas = {for (final f in [...state.feed, ...state.pictures]) f.post.id: f.post.conceptId};
    // A picture reel waits until the lesson on its idea has been read, or is no longer in the feed.
    final toRead = {for (final f in state.feed) if (!f.seen) f.post.conceptId};
    final slots = _mix.arrange(
      posts: posts.keys.toList(),
      checks: checks.keys.toList(),
      reels: reels.keys.toList(),
      newReels: {for (final r in state.reels) if (!r.seen && !(r.post.picture != null && toRead.contains(r.post.conceptId))) r.post.id},
      pictures: pictures.keys.toList(),
      ideaOf: (id) => ideas[id],
      topicOf: (id) => state.topicOf(posts[id]!.post.conceptId)?.key,
    );
    final left = slots.length - 1 - slots.lastIndexWhere((s) => s.kind == SlotKind.post); // pictures after the last post
    final tail = [if (hasFeedTail(state)) const FeedTail(key: ValueKey('tail')), ...comingUpList(context, state)];

    Widget slot(FeedSlot s) => switch (s.kind) {
          SlotKind.post => SeenTracker(
              key: ValueKey(s.id),
              id: s.id,
              onSeen: () => state.markSeen(s.id),
              child: cardOf(posts[s.id]!),
            ),
          SlotKind.picture => SeenTracker(key: ValueKey(s.id), id: s.id, onSeen: () => state.markSeen(s.id), child: cardOf(pictures[s.id]!)),
          SlotKind.check => QuizCard(checks[s.id]!, key: ValueKey(s.id)),
          SlotKind.reel => ReelCard(reels[s.id]!, key: ValueKey(s.id)),
          SlotKind.strip => TopicStrip(s.id, key: ValueKey('strip ${s.id}')),
        };

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: const Row(children: [IntBookLogo(size: 30), SizedBox(width: 10), Text('IntBook', style: TextStyle(fontWeight: FontWeight.w800))]),
        actions: [
          IconButton(
            tooltip: 'Saved',
            icon: const Icon(Icons.bookmarks_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SavedScreen())),
          ),
        ],
        // No loading line here: writing ahead takes many minutes, and there is something to read meanwhile.
        // The empty feed, the end of the feed and Library say what is going on.
      ),
      body: RefreshIndicator(
        onRefresh: () {
          _mix.reset(); // the reader is at the top: the feed may be laid out anew
          return state.pull();
        },
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (n) {
            // depth 0: the feed itself, not a carousel inside it.
            // The pictures and the "coming up" list after the last post are not something to run out of.
            if (n.depth == 0 && n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 2500 + 130 * state.comingUp.length + 450 * left) state.nearEnd();
            return false;
          },
          child: slots.isEmpty
              ? const WaitingList()
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 24),
                  itemCount: 1 + slots.length + tail.length,
                  itemBuilder: (context, i) {
                    // Always there, so circles that appear later don't shift the posts.
                    if (i == 0) return TopicRings.any(state) ? const Column(children: [TopicRings(), Divider(height: 1)]) : const SizedBox();
                    if (i > slots.length) return Padding(padding: const EdgeInsets.fromLTRB(12, 6, 12, 6), child: tail[i - 1 - slots.length]);
                    _mix.built(i - 1);
                    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [slot(slots[i - 1]), const FeedBand()]);
                  },
                ),
        ),
      ),
    );
  }
}

/// The band between two posts.
class FeedBand extends StatelessWidget {
  const FeedBand({super.key});

  @override
  Widget build(BuildContext context) => ColoredBox(color: Theme.of(context).colorScheme.surfaceContainer, child: const SizedBox(height: 8, width: double.infinity));
}

/// The Feed and Reels tabs with nothing to show yet: what the app is doing (or why it isn't), then the
/// ideas already found in the books.
class WaitingList extends StatelessWidget {
  const WaitingList({super.key, this.title});

  /// Replaces the reason's own title when the app is not working on it.
  final String? title;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final soon = comingUpList(context, state);
    final (icon, reason, text) = emptyReason(state);
    final children = [
      if (state.filling && !state.claudeCode)
        const FillStatus()
      else ...[
        EmptyMessage(icon: icon, title: title ?? reason, text: text, top: soon.isEmpty ? 120 : 32),
        if (state.lastFill?.retryable ?? false)
          Center(child: OutlinedButton(onPressed: state.fill, child: const Text('Try now'))),
      ],
      ...soon,
    ];
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(), // so a short list can still be pulled
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      itemCount: children.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, i) => children[i],
    );
  }
}

/// Whether the end of the feed (and of the reels) has something to say.
bool hasFeedTail(AppState state) => state.filling || _tailText(state) != null;

String? _tailText(AppState state) {
  final last = state.lastFill;
  if (last == null) return null;
  if (state.errorText.isNotEmpty) return state.errorText;
  final wait = last.waitingUntil;
  if (wait != null && wait.isAfter(state.services.now())) return _quotaText(wait);
  return last.exhausted ? _exhaustedText : null;
}

String _quotaText(DateTime until) => "Today's free quota is used up. More posts after ${hhmm(until)}.";
const _exhaustedText = "You've reached the end of what your books have to teach here. Add another book in Library to keep going.";

/// The end of the feed: more is being written, or why not yet and what happens next.
class FeedTail extends StatelessWidget {
  const FeedTail({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium!.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (state.filling) ...[
          const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
          const SizedBox(height: 12),
          Text('Writing more from your books…', style: style, textAlign: TextAlign.center),
          if (stageText(state).$2.isNotEmpty) Text(stageText(state).$2, style: style, textAlign: TextAlign.center),
        ] else ...[
          Text(_tailText(state) ?? '', style: style, textAlign: TextAlign.center),
          if (state.lastFill?.retryable ?? false)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton(onPressed: state.fill, child: const Text('Try now')),
            ),
        ],
      ]),
    );
  }
}

/// Why there is nothing to show, as (icon, title, text); the Feed and Reels tabs share it.
(IconData, String, String) emptyReason(AppState state) => state.claudeCode ? _claudeCodeReason(state) : switch (state.block) {
      FeedBlock.noProvider => (Icons.key_outlined, 'No AI set up yet', 'Set up an AI key in Library › Settings, then pull down to start.'),
      FeedBlock.noBooks => (Icons.menu_book_outlined, 'Nothing to read yet', 'Add a book in Library. The first posts come within a few minutes.'),
      FeedBlock.error => (Icons.error_outline, 'Something went wrong', state.errorText),
      FeedBlock.mapping => () {
          final b = state.books.firstWhere((b) => !b.paused && b.status != 'ready');
          return (Icons.hub_outlined, 'Reading your book', '${b.title}: ${b.mappedChapters} of ${b.chapters} chapters read. Pull down to go on.');
        }(),
      FeedBlock.waiting => (Icons.hourglass_bottom, 'Back soon', _quotaText(state.lastFill!.waitingUntil!)),
      FeedBlock.none when state.lastFill?.exhausted ?? false => (Icons.done_all, 'All caught up', _exhaustedText),
      FeedBlock.none => (Icons.edit_note, 'Writing your posts', 'Pull down to fetch the next posts.'),
    };

/// Claude Code mode: the reader's Claude Code writes the posts, so the empty feed points there.
(IconData, String, String) _claudeCodeReason(AppState state) => switch (state.block) {
      FeedBlock.noProvider => (Icons.key_off_outlined, 'GitHub sign-in needed', 'Sign in to GitHub again in Library › Settings.'),
      FeedBlock.noBooks => (Icons.menu_book_outlined, 'Nothing to read yet', 'Add a book in Library. The app sends its text to your private library.'),
      FeedBlock.error => (Icons.error_outline, 'Something went wrong', state.errorText),
      _ => (Icons.terminal, 'Waiting for Claude Code', 'Run /intbook next in Claude Code, then pull down here.'),
    };

class EmptyMessage extends StatelessWidget {
  const EmptyMessage({super.key, required this.icon, required this.title, required this.text, this.top = 120});
  final double top;
  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(32, top, 32, 32),
      child: Column(children: [
        Icon(icon, size: 48, color: theme.colorScheme.primary),
        const SizedBox(height: 16),
        Text(title, style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(text, style: theme.textTheme.bodyLarge!.copyWith(color: theme.colorScheme.onSurfaceVariant), textAlign: TextAlign.center),
      ]),
    );
  }
}
