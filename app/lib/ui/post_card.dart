import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../app/app_state.dart';
import '../core/figure_match.dart';
import '../core/post.dart';
import 'app_scope.dart';
import 'book_figure.dart';
import 'diagram_view.dart';
import 'markdown_lite.dart';
import 'more_text.dart';
import 'post_parts.dart';
import 'post_style.dart';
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
    if (!mounted) return;
    // A post taller than the screen is read once it fills most of it.
    _visible = info.visibleFraction >= 0.6 || info.visibleBounds.height >= 0.6 * MediaQuery.sizeOf(context).height;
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

/// One post in the feed: who posted, then its text, statement, slides or question (see [lookOf]), then what the
/// reader can do with it.
class PostCard extends StatelessWidget {
  const PostCard(this.item, {super.key});

  final FeedItem item;

  @override
  Widget build(BuildContext context) => PostDirection(
        item.post,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          PostHeader(item),
          const SizedBox(height: 10),
          PostBody(item),
          PostActions(item),
          ThreadLink(item),
        ]),
      );
}

/// Arabic posts read right to left; MarkdownLite keeps code blocks left to right.
class PostDirection extends StatelessWidget {
  const PostDirection(this.post, {super.key, required this.child});
  final Post post;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Directionality(textDirection: post.language == 'ar' ? TextDirection.rtl : TextDirection.ltr, child: child);
}

/// The post itself. [whole] shows all of the text (threads); the feed shows the start and "more".
class PostBody extends StatelessWidget {
  const PostBody(this.item, {super.key, this.whole = false});
  final FeedItem item;
  final bool whole;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = item.post;
    // The book's own figure goes before a drawing made for the post.
    final figure = takesFigure(p) ? AppScope.of(context).figureOf(p) : null;
    final look = lookOf(p, figure: figure != null);
    final split = look == PostLook.question ? splitQuestion(p.body) : null;
    Widget side(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: feedSide), child: child);
    final title = Text(p.title, style: theme.textTheme.titleMedium!.copyWith(fontSize: 19, height: 1.25, fontWeight: FontWeight.w700));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (look == PostLook.statement)
        DoubleTapGotIt(item, child: _Statement(item))
      else
        side(DoubleTapGotIt(item, child: Align(alignment: AlignmentDirectional.centerStart, child: title))),
      if (split != null)
        side(Padding(padding: const EdgeInsets.only(top: 6), child: QuestionFirst(id: p.id, question: split.question, answer: split.answer)))
      else if (p.body.trim().isNotEmpty)
        side(Padding(padding: EdgeInsets.only(top: look == PostLook.statement ? 12 : 6), child: whole ? MarkdownLite(p.body) : MoreText(p.body, id: p.id))),
      if (p.slides.isNotEmpty) ...[
        const SizedBox(height: 12),
        DoubleTapGotIt(item, child: SlideCards(p.slides, colour: cardColour(p))),
      ],
      if (figure != null) ...[
        const SizedBox(height: 12),
        DoubleTapGotIt(item, child: BookFigureCard(item, figure)),
      ] else if (p.diagram != null) ...[
        const SizedBox(height: 12),
        DoubleTapGotIt(item, child: ColourCard(colour: cardColour(p), padding: const EdgeInsets.all(12), child: DiagramView(p.diagram!, height: 190))),
      ],
      if (p.newer != null) side(_NewerNote(p.newer!)),
      if (p.kind == PostKind.history) side(Padding(padding: const EdgeInsets.only(top: 8), child: HistorySources(p))),
    ]);
  }
}

/// The title in large type on its coloured card, with the double-tap hint until the reader has used it.
class _Statement extends StatelessWidget {
  const _Statement(this.item);
  final FeedItem item;

  @override
  Widget build(BuildContext context) {
    final hint = !AppScope.of(context).knowsGotIt;
    return ColourCard(
      colour: cardColour(item.post),
      minHeight: 190,
      child: Builder(
        builder: (context) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(item.post.title, style: Theme.of(context).textTheme.headlineSmall!.copyWith(fontSize: 27, height: 1.2, fontWeight: FontWeight.w800)),
          if (hint)
            Padding(
              padding: const EdgeInsets.only(top: 20),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.touch_app_outlined, size: 18, color: Colors.white70),
                const SizedBox(width: 6),
                Flexible(child: Text('Double-tap = Got it', style: Theme.of(context).textTheme.bodySmall!.copyWith(color: Colors.white70))),
              ]),
            ),
        ]),
      ),
    );
  }
}

/// 🌐 web with each source as a link, or 💭 general knowledge when the answer had no web lookup.
class HistorySources extends StatelessWidget {
  const HistorySources(this.p, {super.key});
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
