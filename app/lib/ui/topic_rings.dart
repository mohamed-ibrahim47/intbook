import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../core/topics.dart';
import 'app_scope.dart';
import 'post_parts.dart' show feedSide;
import 'topic_screen.dart';

/// A circle that fills up with [value] (0..1) and says [text].
class Ring extends StatelessWidget {
  const Ring({super.key, required this.value, this.text = '', this.size = 62, this.stroke = 4});
  final double value;
  final String text;
  final double size;
  final double stroke;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(alignment: Alignment.center, children: [
        Positioned.fill(
          child: Padding(
            padding: EdgeInsets.all(stroke / 2),
            child: CircularProgressIndicator(value: value, strokeWidth: stroke, backgroundColor: theme.colorScheme.outlineVariant),
          ),
        ),
        Text(text, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: size * 0.24, fontWeight: FontWeight.w700, color: theme.colorScheme.onSurface)),
      ]),
    );
  }
}

/// The circles above the feed: checks to review, then topics with how much of each was read.
class TopicRings extends StatelessWidget {
  const TopicRings({super.key});

  static int reviews(AppState state) => state.checks.where((c) => c.answered == null).length;
  static bool any(AppState state) => state.topics.isNotEmpty || reviews(state) > 0;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final due = reviews(state);
    Widget circle(String key, String label, Ring ring, String says, bool quiet, Widget Function() screen) => Semantics(
          key: ValueKey('ring $key'),
          button: true,
          label: says,
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen())),
            child: SizedBox(
              width: 80,
              child: Column(children: [
                ring,
                const SizedBox(height: 6),
                Text(label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall!.copyWith(height: 1.2, color: quiet ? theme.colorScheme.onSurfaceVariant : theme.colorScheme.onSurface)),
              ]),
            ),
          ),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (due > 0) circle('review', 'Review', Ring(value: 1, text: '$due'), 'Review, $due waiting', false, () => const ReviewScreen()),
        for (final t in ringOrder(state.topics))
          circle(t.key, t.title, Ring(value: t.percent, text: '${percentOf(t)}%'), '${t.title}, ${percentOf(t)} percent read', t.done == 0, () => TopicScreen(t.key)),
      ]),
    );
  }
}

/// Whole percent; never 100 while something is unread, never 0 once something was read.
int percentOf(Topic t) => t.done == 0 ? 0 : (t.done == t.total ? 100 : (t.percent * 100).round().clamp(1, 99));

/// "Replication: 6 of 14 ideas", between posts.
class TopicStrip extends StatelessWidget {
  const TopicStrip(this.topicKey, {super.key});
  final String topicKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = AppScope.of(context).topics.where((t) => t.key == topicKey).firstOrNull;
    if (t == null) return const SizedBox();
    return InkWell(
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TopicScreen(t.key))),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: feedSide, vertical: 14),
        child: Row(children: [
          Ring(value: t.percent, size: 46),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${t.title}: ${t.done} of ${t.total} ideas', style: theme.textTheme.titleSmall!.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(t.next == null ? 'You have read all of it.' : 'Next: ${t.next!.name}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ]),
          ),
        ]),
      ),
    );
  }
}
