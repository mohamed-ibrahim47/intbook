import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../engine/feed_filler.dart';
import 'app_scope.dart';
import 'shell.dart';

/// After this long on one request the reader is told that it is slow, not stuck.
const slowAfter = Duration(seconds: 40);

/// What the app is doing right now, as (title, detail).
(String, String) stageText(AppState state) {
  final s = state.stage;
  final about = s == null || s.detail.isEmpty ? '' : '“${s.detail}”${s.others > 0 ? ' and ${s.others} more' : ''}';
  final first = state.feed.isEmpty;
  return switch (s?.step) {
    null => ('Getting ready', ''),
    FillStep.reading => ('Reading your book', s!.detail),
    FillStep.linking => ('Linking your books', s!.detail),
    FillStep.writing => (first ? 'Writing your first post' : 'Writing new posts', about),
    FillStep.more => ('Writing more examples', about),
    FillStep.history => ('Looking into the history', about),
  };
}

String _clock(Duration d) => d.inMinutes == 0 ? '${d.inSeconds} s' : '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// The waiting reader's card: the step, what it is about, a running clock, how far the book is read, and
/// what went wrong a moment ago. Only for a running fill.
class FillStatus extends StatefulWidget {
  const FillStatus({super.key, this.calm = false});

  /// There are posts to read, so nobody is waiting: only what is being written, with nothing that moves.
  final bool calm;

  @override
  State<FillStatus> createState() => _FillStatusState();
}

class _FillStatusState extends State<FillStatus> {
  Timer? _tick;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _setClock();
  }

  @override
  void didUpdateWidget(FillStatus old) {
    super.didUpdateWidget(old);
    if (old.calm != widget.calm) _setClock();
  }

  /// One clock at most: the tabs stay alive when hidden.
  void _setClock() {
    _tick?.cancel();
    _tick = TabActive.of(context) && !widget.calm ? Timer.periodic(const Duration(seconds: 1), (_) => setState(() {})) : null;
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium!.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final small = theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final (title, detail) = stageText(state);
    final calm = widget.calm;
    final since = state.stageSince;
    final passed = since == null ? Duration.zero : state.services.now().difference(since);
    final trouble = state.stage?.trouble ?? '';
    final reading = state.books.where((b) => !b.paused && b.status != 'ready' && b.chapters > 0).firstOrNull;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            calm
                ? Icon(Icons.edit_note, size: 24, color: theme.colorScheme.primary)
                : const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
            const SizedBox(width: 12),
            Expanded(child: Text(title, style: theme.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700))),
            if (!calm) Text(_clock(passed), style: muted),
          ]),
          if (detail.isNotEmpty) ...[const SizedBox(height: 8), Text(detail, style: theme.textTheme.bodyLarge)],
          if (!calm && passed >= slowAfter) ...[
            const SizedBox(height: 8),
            Text('The AI server is slow right now. The app is still waiting for its answer.', style: muted),
          ],
          if (trouble.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('A moment ago: ${trouble.length > 140 ? '${trouble.substring(0, 140)}…' : trouble}', style: muted.copyWith(color: theme.colorScheme.error)),
          ],
          if (!calm && reading != null) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: reading.mappedChapters / reading.chapters, minHeight: 6),
            ),
            const SizedBox(height: 6),
            Text('${reading.title}: ${reading.mappedChapters} of ${reading.chapters} chapters read', style: small),
          ],
          const SizedBox(height: 10),
          Text(
              calm
                  ? 'Keep reading: new posts join your feed by themselves. Writing pauses when you leave the app.'
                  : 'Keep IntBook open: writing pauses when you leave the app.',
              style: small),
        ]),
      ),
    );
  }
}

/// "Coming up": ideas already found in the books, readable before their posts are written.
List<Widget> comingUpList(BuildContext context, AppState state) {
  if (state.comingUp.isEmpty) return const [];
  final theme = Theme.of(context);
  final muted = theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onSurfaceVariant);
  return [
    Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Coming up in your books', style: theme.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text('AI one-line summaries. The posts will quote the pages.', style: muted),
      ]),
    ),
    for (final c in state.comingUp)
      Card(
        key: ValueKey('soon ${c.id}'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c.name, style: theme.textTheme.titleSmall!.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(c.summary, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 6),
            Text(c.source, style: muted),
          ]),
        ),
      ),
  ];
}
