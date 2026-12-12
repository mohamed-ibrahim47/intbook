import 'package:flutter/material.dart';

import '../app/app_state.dart';
import 'app_scope.dart';
import 'logo.dart';
import 'post_card.dart';
import 'saved_screen.dart';
import 'quiz_card.dart';


class FeedScreen extends StatelessWidget {
  const FeedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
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
        bottom: state.filling
            ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
            : null,
      ),
      body: RefreshIndicator(
        onRefresh: state.pull,
        child: state.feed.isEmpty && state.checks.isEmpty
            ? ListView(children: [() {
                final (icon, title, text) = emptyReason(state);
                return EmptyMessage(icon: icon, title: title, text: text);
              }()])
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                itemCount: state.checks.length + state.feed.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, i) {
                  if (i < state.checks.length) return QuizCard(state.checks[i], key: ValueKey(state.checks[i].post.id));
                  final item = state.feed[i - state.checks.length];
                  return SeenTracker(
                    key: ValueKey(item.post.id),
                    id: item.post.id,
                    onSeen: () => state.markSeen(item.post.id),
                    child: PostCard(item),
                  );
                },
              ),
      ),
    );
  }
}

/// Why there is nothing to show, as (icon, title, text); the Feed and Reels tabs share it.
(IconData, String, String) emptyReason(AppState state) => state.claudeCode ? _claudeCodeReason(state) : switch (state.block) {
      FeedBlock.noProvider => (Icons.key_outlined, 'No AI set up yet', 'Set up an AI key in Library › Settings, then pull down to start.'),
      FeedBlock.noBooks => (Icons.menu_book_outlined, 'Nothing to read yet', 'Add a book in Library. Posts start once its map is built.'),
      FeedBlock.error => (Icons.error_outline, 'Something went wrong', state.errorText),
      FeedBlock.mapping => () {
          final b = state.books.firstWhere((b) => !b.paused && b.status != 'ready');
          return (Icons.hub_outlined, 'Reading your book', 'Building the map of ${b.title} (${b.mappedChapters} / ${b.chapters} chapters). Posts start when it is done.');
        }(),
      FeedBlock.waiting => (Icons.hourglass_bottom, 'Back soon', "Today's free quota is used up. More posts after ${hhmm(state.lastFill!.waitingUntil!)}."),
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
  const EmptyMessage({super.key, required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 120, 32, 32),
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
