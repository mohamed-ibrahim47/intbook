import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../core/post.dart';
import 'app_scope.dart';
import 'feed_screen.dart' show EmptyMessage;
import 'markdown_lite.dart';
import 'post_card.dart';
import 'post_parts.dart';
import 'reel_card.dart';

/// Opens an idea's thread; [ask] puts the cursor in the question box.
void openThread(BuildContext context, String conceptId, {bool ask = false}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ThreadScreen(conceptId, ask: ask)));

/// Everything about one idea, joined by a line: the lesson, its follow-ups and reels, then the reader's
/// questions with the book's answers. The box at the bottom asks another one.
class ThreadScreen extends StatefulWidget {
  const ThreadScreen(this.conceptId, {super.key, this.ask = false});
  final String conceptId;
  final bool ask;

  @override
  State<ThreadScreen> createState() => _ThreadScreenState();
}

class _ThreadScreenState extends State<ThreadScreen> {
  AppState? _state;
  List<FeedItem>? _items;
  final _question = TextEditingController();

  /// Sits just above the newest thing in the thread.
  final _newest = GlobalKey();

  /// The question on its way, then why it got no answer.
  String? _asking;
  String _problem = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = AppScope.of(context);
    if (identical(s, _state)) return;
    _state?.removeListener(_load);
    _state = s..addListener(_load);
    _load();
  }

  int _loads = 0;

  Future<void> _load() async {
    final run = ++_loads;
    final items = await _state!.thread(widget.conceptId);
    if (mounted && run == _loads) setState(() => _items = items);
  }

  @override
  void dispose() {
    _state?.removeListener(_load);
    _question.dispose();
    super.dispose();
  }

  void _showNewest() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final at = _newest.currentContext;
        if (at != null) Scrollable.ensureVisible(at, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      });

  Future<void> _send() async {
    final q = _question.text.trim();
    if (q.isEmpty || _asking != null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _asking = q;
      _problem = '';
    });
    _question.clear();
    _showNewest();
    final r = await _state!.ask(widget.conceptId, q);
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    setState(() {
      _asking = null;
      _problem = r.answer == null ? r.message : '';
      if (r.answer == null && _question.text.isEmpty) _question.text = q; // ready to be asked again
    });
    _showNewest();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final items = _items;
    final name = items?.firstOrNull?.conceptName ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('Thread', style: TextStyle(fontWeight: FontWeight.w800))),
      body: Column(children: [
        Expanded(
          child: items == null
              ? const SizedBox()
              : items.isEmpty
                  ? const EmptyMessage(icon: Icons.forum_outlined, title: 'Nothing here yet', text: 'The posts on this idea are still to be written.')
                  // A column, not a lazy list: only then is the way to the newest thing known.
                  : SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      for (final (i, item) in items.indexed) ...[
                        if (i == items.length - 1 && _asking == null && _problem.isEmpty) SizedBox(key: _newest),
                        _seen(state, item, _Entry(item, first: i == 0, last: i == items.length - 1 && _asking == null)),
                      ],
                      if (_asking != null || _problem.isNotEmpty) SizedBox(key: _newest),
                      if (_asking != null) _Waiting(_asking!),
                      if (_problem.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(feedSide, 16, feedSide, 0),
                          child: Text(_problem, style: theme.textTheme.bodyMedium!.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                        ),
                    ])),
        ),
        if (state.canAsk && (items?.isNotEmpty ?? false)) _box(theme, name),
      ]),
    );
  }

  /// Reading a post here counts like reading it in the feed; a reel counts when it is watched.
  /// The wrapper stays the same once a post is read, so a carousel in it keeps its slide.
  Widget _seen(AppState state, FeedItem item, Widget child) => SeenTracker(
      key: ValueKey(item.post.id),
      id: 'thread ${item.post.id}',
      onSeen: () {
        if (!item.seen && item.post.kind != PostKind.reel) state.markSeen(item.post.id);
      },
      child: child);

  Widget _box(ThemeData theme, String name) {
    final scheme = theme.colorScheme;
    final border = OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide(color: scheme.outlineVariant));
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: scheme.outlineVariant))),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: TextField(
                controller: _question,
                autofocus: widget.ask,
                minLines: 1,
                maxLines: 4,
                maxLength: 400,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                decoration: InputDecoration(
                  hintText: name.isEmpty ? 'Ask this book' : 'Ask this book about $name',
                  hintMaxLines: 1,
                  counterText: '',
                  filled: true,
                  fillColor: scheme.surfaceContainer,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                  border: border,
                  enabledBorder: border,
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(tooltip: 'Send', onPressed: _asking == null ? _send : null, icon: const Icon(Icons.arrow_upward)),
          ]),
        ),
      ),
    );
  }
}

const _gutter = feedSide + 40 + 12;

/// One post of the thread: its picture on the left with the line that joins it to the next one.
class _Entry extends StatelessWidget {
  const _Entry(this.item, {required this.first, required this.last});
  final FeedItem item;
  final bool first, last;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = item.post;
    final muted = theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final answer = p.kind == PostKind.answer;
    final pill = answer ? null : pillOf(p);
    final size = first ? 40.0 : 28.0;
    return PostDirection(
      p,
      child: Stack(children: [
        if (!last)
          PositionedDirectional(
              start: feedSide + 19, top: 12 + size + 6, bottom: -4, width: 2, child: ColoredBox(color: theme.colorScheme.outlineVariant)),
        PositionedDirectional(
          start: feedSide + (40 - size) / 2,
          top: 12,
          child: answer
              ? CircleAvatar(
                  radius: size / 2,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  child: Icon(Icons.person_outline, size: 18, color: theme.colorScheme.onSurface))
              : BookAvatar(item, size: size),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: _gutter, top: 4),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (first)
                    Text(p.kind == PostKind.history ? 'History' : item.bookTitle,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall!.copyWith(fontWeight: FontWeight.w700)),
                  Wrap(spacing: 8, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (pill != null) Pill(pill),
                    Text(
                        answer
                            ? 'You asked'
                            : [
                                if (first) item.conceptName,
                                if (!first && p.kind == PostKind.history) 'History',
                                if (p.kind == PostKind.reel) 'Reel',
                                item.pages,
                              ].where((s) => s.isNotEmpty).join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: muted),
                  ]),
                ]),
              ),
              PostMenu(item, full: true),
            ]),
          ),
          // Cards and text carry the feed's own side margin, so the gutter is that much narrower.
          Padding(
            padding: const EdgeInsetsDirectional.only(start: _gutter - feedSide, bottom: 12),
            child: switch (p.kind) {
              PostKind.reel => ReelTile(item),
              PostKind.answer => _Answer(item),
              _ => PostBody(item, whole: true),
            },
          ),
        ]),
      ]),
    );
  }
}

/// The question, the book's answer, and the quotes it rests on.
class _Answer extends StatelessWidget {
  const _Answer(this.item);
  final FeedItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final p = item.post;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: feedSide),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(p.title, style: theme.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        MarkdownLite(p.body),
        for (final c in p.citations)
          Directionality(
            textDirection: TextDirection.ltr, // the book's own words
            child: Container(
              margin: const EdgeInsets.only(top: 4, bottom: 4),
              padding: const EdgeInsets.only(left: 10),
              decoration: BoxDecoration(border: Border(left: BorderSide(color: theme.colorScheme.primary, width: 2))),
              child: Text('“${c.quote.trim()}”', style: muted.copyWith(fontStyle: FontStyle.italic)),
            ),
          ),
        Text('📖 ${item.bookTitle}${item.pages.isEmpty ? '' : ', ${item.pages}'}', style: muted),
      ]),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting(this.question);
  final String question;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(_gutter, 12, feedSide, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(question, style: theme.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Row(children: [
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5)),
          const SizedBox(width: 10),
          Expanded(child: Text('Looking through the pages…', style: theme.textTheme.bodyMedium!.copyWith(color: theme.colorScheme.onSurfaceVariant))),
        ]),
      ]),
    );
  }
}
