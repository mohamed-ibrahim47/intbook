import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../app/app_state.dart';
import '../core/post.dart';
import 'app_scope.dart';
import 'diagram_view.dart';
import 'markdown_lite.dart';
import 'shell.dart';

/// Calls [onSeen] once, after the child has been at least 60 % on screen for [after] (design §5.5).
class SeenTracker extends StatefulWidget {
  const SeenTracker({super.key, required this.id, required this.onSeen, required this.child, this.after = const Duration(seconds: 3)});

  final String id;
  final VoidCallback onSeen;
  final Widget child;
  final Duration after;

  @override
  State<SeenTracker> createState() => _SeenTrackerState();
}

class _SeenTrackerState extends State<SeenTracker> with WidgetsBindingObserver {
  Timer? _timer;
  bool _done = false;
  bool _visible = false;
  bool _tabActive = true;
  bool _resumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final s = WidgetsBinding.instance.lifecycleState;
    _resumed = s == null || s == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tabActive = TabActive.of(context);
    _update();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _update();
  }

  void _changed(VisibilityInfo info) {
    _visible = info.visibleFraction >= 0.6;
    _update();
  }

  /// The 3 s count runs only while the card is on screen, in the open tab, with the app in front.
  void _update() {
    if (_done || !mounted) return;
    if (_visible && _tabActive && _resumed) {
      _timer ??= Timer(widget.after, () {
        _done = true;
        widget.onSeen();
      });
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      VisibilityDetector(key: ValueKey('seen-${widget.id}'), onVisibilityChanged: _changed, child: widget.child);
}

/// Opens a history card's source in the browser. Replaced in tests.
Future<bool> defaultOpenLink(Uri u) => launchUrl(u, mode: LaunchMode.externalApplication);
Future<bool> Function(Uri) openLink = defaultOpenLink;

class PostCard extends StatelessWidget {
  const PostCard(this.item, {super.key});

  final FeedItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final state = AppScope.of(context);
    final p = item.post;
    return Card(
      child: Directionality(
        // Arabic posts read right to left; MarkdownLite keeps code blocks left to right.
        textDirection: p.language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(item.conceptName.toUpperCase(),
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall!.copyWith(color: scheme.onSurfaceVariant, letterSpacing: 0.8)),
            ),
            if (p.adds || p.kind == PostKind.history)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(border: Border.all(color: scheme.primary), borderRadius: BorderRadius.circular(20)),
                child: Text(p.kind == PostKind.history ? 'HISTORY' : 'What this book adds',
                    style: theme.textTheme.labelSmall!.copyWith(color: scheme.primary)),
              ),
          ]),
          const SizedBox(height: 6),
          Text(p.title, style: theme.textTheme.titleLarge!.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          if (p.body.isNotEmpty) MarkdownLite(p.body),
          if (p.kind == PostKind.carousel) _Carousel(p.slides),
          if (p.newer != null) _NewerNote(p.newer!),
          const SizedBox(height: 4),
          if (p.kind == PostKind.history) _HistorySources(p) else
          Text('📖 ${item.bookTitle}${item.pages.isEmpty ? '' : ', ${item.pages}'}',
              style: theme.textTheme.bodySmall!.copyWith(color: scheme.onSurfaceVariant)),
          // A Wrap, not a Row: with large text "This is wrong" moves to its own line instead of overflowing.
          Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              TextButton.icon(
                onPressed: () => state.dismiss(p.id),
                icon: const Icon(Icons.check, size: 18),
                label: const Text('Got it'),
              ),
              if (item.seen)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text('Seen', style: theme.textTheme.labelSmall!.copyWith(color: scheme.onSurfaceVariant)),
                ),
              IconButton(
                tooltip: 'Save',
                onPressed: () => state.toggleSave(p.id),
                icon: Icon(item.saved ? Icons.bookmark : Icons.bookmark_border, color: item.saved ? scheme.primary : null),
              ),
            ]),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: scheme.onSurfaceVariant),
              onPressed: () => _flag(context, p.id),
              icon: const Icon(Icons.report_outlined, size: 18),
              label: const Text('This is wrong'),
            ),
          ]),
        ]),
        ),
      ),
    );
  }

  Future<void> _flag(BuildContext context, String postId) => showFlagDialog(context, postId);
}

/// "⚠ This is wrong": asks what is wrong, then saves the note and rewrites the post (posts and reels).
Future<void> showFlagDialog(BuildContext context, String postId) async {
  final state = AppScope.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final note = await showDialog<String>(context: context, builder: (_) => const _FlagDialog());
  if (note == null || note.trim().isEmpty) return;
  // A rewrite takes a few seconds: say so, then show how it went.
  // Long enough to outlast the rewrite (often 10-30 s); hidden as soon as the result arrives.
  if (state.hasProvider) messenger?.showSnackBar(const SnackBar(content: Text('Rewriting from the book…'), duration: Duration(minutes: 2)));
  final result = await state.flag(postId, note.trim());
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(result)));
}

/// Owns its text controller, so it outlives the dialog's closing animation.
class _FlagDialog extends StatefulWidget {
  const _FlagDialog();

  @override
  State<_FlagDialog> createState() => _FlagDialogState();
}

class _FlagDialogState extends State<_FlagDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text("What's wrong?"),
        content: TextField(
          controller: _controller,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'For example: the quote is not on that page'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, _controller.text), child: const Text('Send')),
        ],
      );
}

class _Carousel extends StatefulWidget {
  const _Carousel(this.slides);
  final List<Slide> slides;

  @override
  State<_Carousel> createState() => _CarouselState();
}

class _CarouselState extends State<_Carousel> {
  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(children: [
      SizedBox(
        height: 220 + MediaQuery.textScalerOf(context).scale(16) * 1.35 * 4 + 34,
        child: PageView(
          controller: _controller,
          onPageChanged: (i) => setState(() => _page = i),
          children: [
            for (final s in widget.slides)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: scheme.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: scheme.outlineVariant)),
                child: Column(children: [
                  if (s.diagram != null) Expanded(child: DiagramView(s.diagram!, height: 200)) else const Spacer(),
                  const SizedBox(height: 10),
                  Text(s.caption, textAlign: TextAlign.center, style: theme.textTheme.bodyLarge, maxLines: 4, overflow: TextOverflow.ellipsis),
                  if (s.diagram == null) const Spacer(),
                ]),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < widget.slides.length; i++)
          Container(
            width: i == _page ? 16 : 6,
            height: 6,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(color: i == _page ? scheme.primary : scheme.outlineVariant, borderRadius: BorderRadius.circular(3)),
          ),
      ]),
      const SizedBox(height: 8),
    ]);
  }
}

/// 🌐 web with each source as a link, or 💭 general knowledge when the answer had no web lookup.
class _HistorySources extends StatelessWidget {
  const _HistorySources(this.p);
  final Post p;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onSurfaceVariant);
    if (p.links.isEmpty) return Text('💭 general knowledge', style: muted);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('🌐 web', style: muted),
      for (final l in p.links) _Link(l.title, l.url),
    ]);
  }
}

class _Link extends StatelessWidget {
  const _Link(this.label, this.url);
  final String label;
  final String url;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: () => openLink(Uri.parse(url)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.primary, decoration: TextDecoration.underline)),
      ),
    );
  }
}

/// The book's version stays; this box says what newer sources report (design §5.4).
class _NewerNote extends StatelessWidget {
  const _NewerNote(this.n);
  final NewerNote n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('🌐 Newer sources say', style: theme.textTheme.labelMedium!.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(n.text, style: theme.textTheme.bodyMedium),
        if (n.url != null) _Link('Source', n.url!),
      ]),
    );
  }
}
