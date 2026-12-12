import 'package:flutter/material.dart';

import '../app/app_state.dart';
import 'app_scope.dart';

/// A quick check (design §5.4): multiple choice on a concept seen days ago. After an answer it shows
/// right/wrong and the explanation until Continue.
class QuizCard extends StatelessWidget {
  const QuizCard(this.item, {super.key});

  final FeedItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final state = AppScope.of(context);
    final quiz = item.post.quiz!;
    final picked = item.answered;
    final correct = picked == quiz.answer;
    const good = Color(0xFF2EB67D), bad = Color(0xFFE5484D);
    final card = Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: scheme.primary.withValues(alpha: 0.6))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('QUICK CHECK · ${item.conceptName.toUpperCase()}',
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall!.copyWith(color: scheme.primary, letterSpacing: 0.8)),
          const SizedBox(height: 8),
          Text(quiz.question, style: theme.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          for (var i = 0; i < quiz.options.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  side: BorderSide(
                      color: picked == null
                          ? scheme.outlineVariant
                          : i == quiz.answer
                              ? good
                              : i == picked
                                  ? bad
                                  : scheme.outlineVariant),
                ),
                onPressed: picked == null ? () => state.answer(item.post.id, i) : null,
                child: Row(children: [
                  Expanded(child: Text(quiz.options[i], style: theme.textTheme.bodyLarge)),
                  if (picked != null && i == quiz.answer) const Icon(Icons.check_circle, color: good, size: 20),
                  if (picked != null && i == picked && !correct) const Icon(Icons.cancel, color: bad, size: 20),
                ]),
              ),
            ),
          if (picked != null) ...[
            const SizedBox(height: 4),
            Text(correct ? 'Correct' : 'Not quite',
                style: theme.textTheme.titleSmall!.copyWith(color: correct ? good : bad, fontWeight: FontWeight.w700)),
            if (quiz.explanation.isNotEmpty) ...[const SizedBox(height: 4), Text(quiz.explanation, style: theme.textTheme.bodyMedium)],
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(onPressed: () => state.dismissCheck(item.post.id), child: const Text('Continue')),
            ),
          ],
          Text('📖 ${item.bookTitle}${item.pages.isEmpty ? '' : ', ${item.pages}'}',
              style: theme.textTheme.bodySmall!.copyWith(color: scheme.onSurfaceVariant)),
        ]),
      ),
    );
    return Directionality(textDirection: item.post.language == 'ar' ? TextDirection.rtl : TextDirection.ltr, child: card);
  }
}
