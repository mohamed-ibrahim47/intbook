import 'package:flutter/material.dart';

import '../core/map_model.dart' show ConceptState;
import 'app_scope.dart';
import 'feed_screen.dart' show EmptyMessage, FeedBand;
import 'quiz_card.dart';
import 'thread_screen.dart';
import 'topic_rings.dart';

/// One topic: its progress and every idea in it. An idea with posts opens its thread.
class TopicScreen extends StatelessWidget {
  const TopicScreen(this.topicKey, {super.key});
  final String topicKey;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final t = state.topics.where((t) => t.key == topicKey).firstOrNull;
    if (t == null) {
      return Scaffold(appBar: AppBar(), body: const EmptyMessage(icon: Icons.menu_book_outlined, title: 'Not here any more', text: 'The book was paused or removed.'));
    }
    final book = state.books.where((b) => b.id == t.bookId).firstOrNull?.title ?? '';
    final next = t.next?.id;
    return Scaffold(
      appBar: AppBar(title: Text(t.title, style: const TextStyle(fontWeight: FontWeight.w800))),
      body: ListView.builder(
        itemCount: t.ideas.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Row(children: [
                Ring(value: t.percent, text: '${percentOf(t)}%', size: 76, stroke: 5),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${t.done} of ${t.total} ideas read', style: theme.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
                    if (book != t.title) Text(book, style: muted),
                  ]),
                ),
              ]),
            );
          }
          final idea = t.ideas[i - 1];
          final posts = state.threadSizes[idea.id] ?? 0;
          return ListTile(
            enabled: posts > 0,
            leading: Icon(switch (idea.state) {
              ConceptState.passed => Icons.verified,
              ConceptState.seen => Icons.check_circle_outline,
              ConceptState.notSeen => Icons.radio_button_unchecked,
            }, color: idea.state == ConceptState.notSeen ? null : theme.colorScheme.primary),
            title: Text(idea.name),
            subtitle: Text(
                [
                  if (idea.id == next) 'Next',
                  if (idea.state == ConceptState.passed) 'Passed',
                  posts == 0 ? 'Not written yet' : '$posts post${posts == 1 ? '' : 's'}',
                ].join(' · '),
                style: muted),
            trailing: posts > 0 ? const Icon(Icons.chevron_right) : null,
            onTap: () => openThread(context, idea.id),
          );
        },
      ),
    );
  }
}

/// The quick checks waiting today, on their own.
class ReviewScreen extends StatelessWidget {
  const ReviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final checks = AppScope.of(context).checks;
    return Scaffold(
      appBar: AppBar(title: const Text('Review', style: TextStyle(fontWeight: FontWeight.w800))),
      body: checks.isEmpty
          ? const EmptyMessage(icon: Icons.done_all, title: 'Nothing to review', text: 'Quick checks come back a day after you first read an idea.')
          : ListView.separated(
              itemCount: checks.length,
              separatorBuilder: (_, _) => const FeedBand(),
              itemBuilder: (_, i) => QuizCard(checks[i], key: ValueKey(checks[i].post.id)),
            ),
    );
  }
}
