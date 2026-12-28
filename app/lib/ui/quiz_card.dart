import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../core/post.dart';
import 'app_scope.dart';
import 'post_card.dart' show PostDirection;
import 'post_parts.dart';

/// "today", "yesterday", "3 days ago".
String daysAgo(DateTime then, DateTime now) => switch (now.difference(then).inHours ~/ 24) {
      <= 0 => 'today',
      1 => 'yesterday',
      final n => '$n days ago',
    };

/// "tomorrow", "in 7 days".
String inDays(DateTime then, DateTime now) {
  final n = (then.difference(now).inHours / 24).round();
  return n <= 1 ? 'tomorrow' : 'in $n days';
}

/// A quick check (design §5.4), drawn like a poll: multiple choice on an idea read days ago. After an answer it
/// shows right/wrong, the explanation, and when the idea is asked again.
class QuizCard extends StatelessWidget {
  const QuizCard(this.item, {super.key});

  final FeedItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final state = AppScope.of(context);
    final now = state.services.now();
    final quiz = item.post.quiz!;
    final picked = item.answered;
    final correct = picked == quiz.answer;
    final next = item.nextCheck == null ? '' : ' ${correct ? 'Next check' : 'I will ask again'} ${inDays(item.nextCheck!, now)}.';
    return PostDirection(
      item.post,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PostHeader(item, note: item.readAt == null ? null : 'You read this ${daysAgo(item.readAt!, now)}'),
        Padding(
          padding: const EdgeInsets.fromLTRB(feedSide, 10, feedSide, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(quiz.question, style: theme.textTheme.titleMedium!.copyWith(fontSize: 19, height: 1.25, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            PollOptions(quiz, picked: picked, onPick: (i) => state.answer(item.post.id, i)),
            if (picked != null) ...[
              const SizedBox(height: 2),
              Text('${correct ? 'Right.' : 'Not quite.'}$next',
                  style: theme.textTheme.titleSmall!.copyWith(color: correct ? scheme.primary : scheme.error, fontWeight: FontWeight.w700)),
              if (quiz.explanation.isNotEmpty) ...[const SizedBox(height: 4), Text(quiz.explanation, style: theme.textTheme.bodyMedium)],
              if (item.readAt != null) // otherwise the header already says it
                PlaceLine(item, name: item.conceptName),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// A question's answers, like a poll: after a pick the right one is marked, and a wrong pick too.
class PollOptions extends StatelessWidget {
  const PollOptions(this.quiz, {super.key, required this.picked, required this.onPick});
  final Quiz quiz;
  final int? picked;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, text) in quiz.options.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _Option(
              text: text,
              right: picked != null && i == quiz.answer,
              wrong: picked == i && i != quiz.answer,
              faded: picked != null && i != quiz.answer && i != picked,
              onTap: picked == null ? () => onPick(i) : null,
            ),
          ),
      ]);
}

class _Option extends StatelessWidget {
  const _Option({required this.text, required this.right, required this.wrong, required this.faded, required this.onTap});
  final String text;
  final bool right, wrong, faded;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colour = right ? scheme.primary : (wrong ? scheme.error : scheme.outlineVariant);
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        alignment: AlignmentDirectional.centerStart,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        backgroundColor: right || wrong ? colour.withValues(alpha: 0.16) : null,
        disabledBackgroundColor: right || wrong ? colour.withValues(alpha: 0.16) : null,
        side: BorderSide(color: colour, width: right || wrong ? 1.5 : 1),
      ),
      onPressed: onTap,
      child: Row(children: [
        Expanded(
          child: Text(text,
              style: theme.textTheme.bodyLarge!.copyWith(
                  color: faded ? scheme.onSurfaceVariant : scheme.onSurface, fontWeight: right ? FontWeight.w700 : FontWeight.w400)),
        ),
        if (right) Icon(Icons.check_circle, color: colour, size: 22),
        if (wrong) Icon(Icons.cancel, color: colour, size: 22),
      ]),
    );
  }
}
