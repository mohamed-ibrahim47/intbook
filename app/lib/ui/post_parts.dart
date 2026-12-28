import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_state.dart';
import '../core/book_pictures.dart';
import '../core/post.dart';
import '../engine/more_writer.dart' show angleLabels;
import 'app_scope.dart';
import 'book_page_screen.dart';
import 'diagram_view.dart';
import 'flag_dialog.dart';
import 'post_style.dart';
import 'share_post.dart';
import 'thread_screen.dart';

/// Sides of everything in the feed that is not edge to edge.
const feedSide = 16.0;

/// A book's round picture: its initials on its colour. History cards are not the book speaking, so they get
/// their own sign.
class BookAvatar extends StatelessWidget {
  const BookAvatar(this.item, {super.key, this.size = 40});
  final FeedItem item;
  final double size;

  @override
  Widget build(BuildContext context) {
    final history = item.post.kind == PostKind.history;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
            shape: BoxShape.circle, color: history ? Theme.of(context).colorScheme.surfaceContainerHighest : bookColour(AppScope.of(context), item.post.bookId)),
        child: history
            ? Icon(Icons.history_edu, size: size * 0.55, color: Theme.of(context).colorScheme.onSurface)
            : Text(bookInitials(item.bookTitle),
                textScaler: TextScaler.noScaling, style: TextStyle(color: Colors.white, fontSize: size * 0.36, fontWeight: FontWeight.w700)),
      ),
    );
  }
}

/// A small outlined label: "Watch out", "Quick check".
class Pill extends StatelessWidget {
  const Pill(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(border: Border.all(color: theme.colorScheme.primary), borderRadius: BorderRadius.circular(20)),
      child: Text(label, style: theme.textTheme.labelSmall!.copyWith(color: theme.colorScheme.primary)),
    );
  }
}

String pictureName(PictureType t) => switch (t) { PictureType.figure => 'Figure', PictureType.table => 'Table', PictureType.code => 'Code' };

/// The label a post carries, or null for a plain lesson.
String? pillOf(Post p) => switch (p.kind) {
      PostKind.quiz => 'Quick check',
      PostKind.figure when p.quiz != null => 'Guess',
      PostKind.figure => pictureName(p.picture!.type),
      _ => p.adds ? 'What this book adds' : angleLabels[p.angle],
    };

/// Who posted: picture, book, then the idea and its page. [note] replaces the idea.
class PostHeader extends StatelessWidget {
  const PostHeader(this.item, {super.key, this.note});
  final FeedItem item;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = item.post;
    final pill = pillOf(p);
    final muted = theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final sub = note ?? [item.conceptName, item.pages].where((s) => s.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(feedSide, 12, 4, 0),
      child: Row(children: [
        BookAvatar(item),
        const SizedBox(width: 12),
        Expanded(
          child: OpensPage(item, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.kind == PostKind.history ? 'History' : item.bookTitle,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall!.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Wrap(spacing: 8, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (pill != null) Pill(pill),
              if (sub.isNotEmpty) note == null ? PlaceLine(item, name: item.conceptName) : Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
            ]),
          ])),
        ),
        PostMenu(item),
      ]),
    );
  }
}

/// Whether the header may lead to the post's page: the page of a question answers it.
bool _opensPage(FeedItem item) => item.pages.isNotEmpty && pageOpens(item);

/// Whether the book may be opened at this post: there is a page, and it gives no answer away.
bool pageOpens(FeedItem item) => (item.post.citations.isNotEmpty || item.post.picture != null) && (item.post.quiz == null || item.answered != null);

/// Makes everything around the page number open that page too: the number alone is small for a thumb.
class OpensPage extends StatelessWidget {
  const OpensPage(this.item, {super.key, required this.child});
  final FeedItem item;
  final Widget child;

  @override
  Widget build(BuildContext context) => _opensPage(item)
      ? GestureDetector(behavior: HitTestBehavior.opaque, excludeFromSemantics: true, onTap: () => openBookPage(context, item), child: child)
      : child;
}

/// "Leader replica · p. 112": a tap opens that page of the book.
class PlaceLine extends StatelessWidget {
  const PlaceLine(this.item, {super.key, required this.name});
  final FeedItem item;
  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final opens = _opensPage(item);
    final line = Text.rich(
      TextSpan(children: [
        TextSpan(text: name.isEmpty || item.pages.isEmpty ? name : '$name · '),
        if (item.pages.isNotEmpty) TextSpan(text: item.pages, style: opens ? TextStyle(color: theme.colorScheme.primary) : null),
      ]),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onSurfaceVariant),
    );
    if (!opens) return line;
    return Semantics(button: true, hint: 'Opens this page of the book', child: InkWell(onTap: () => openBookPage(context, item), child: line));
  }
}

/// The ⋯ menu. In a thread it also holds what the feed shows as buttons ([full]).
class PostMenu extends StatelessWidget {
  const PostMenu(this.item, {super.key, this.full = false});
  final FeedItem item;
  final bool full;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = item.post;
    PopupMenuItem<VoidCallback> entry(IconData icon, String label, VoidCallback run) => PopupMenuItem(
        value: run, child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 20), const SizedBox(width: 12), Flexible(child: Text(label))]));
    return PopupMenuButton<VoidCallback>(
      tooltip: 'More options',
      icon: Icon(Icons.more_horiz, color: Theme.of(context).colorScheme.onSurfaceVariant),
      onSelected: (run) => run(),
      itemBuilder: (_) => [
        if (full) ...[
          entry(item.saved ? Icons.bookmark : Icons.bookmark_border, item.saved ? 'Remove from saved' : 'Save', () => state.toggleSave(p.id)),
          entry(Icons.ios_share, 'Share', () => shareText(postAsText(item))),
        ],
        if (p.kind == PostKind.figure ? pageOpens(item) : p.citations.isNotEmpty) entry(Icons.menu_book_outlined, 'Open the page in the book', () => openBookPage(context, item)),
        if (p.kind == PostKind.answer)
          entry(Icons.delete_outline, 'Remove', () => state.removeAnswer(p.id))
        else if (p.kind == PostKind.figure)
          entry(Icons.visibility_off_outlined, 'Hide this picture', () => state.hidePicture(p.id)) // the book's own: nothing to rewrite
        else
          entry(Icons.report_outlined, 'This is wrong', () => showFlagDialog(context, p.id)),
      ],
    );
  }
}

/// Got it · Ask · Save · Share.
class PostActions extends StatelessWidget {
  const PostActions(this.item, {super.key});
  final FeedItem item;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final id = item.post.id;
    final style = TextButton.styleFrom(foregroundColor: scheme.onSurface, padding: const EdgeInsets.symmetric(horizontal: 10));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      // A Wrap, not a Row: with large text Save and Share move to their own line instead of overflowing.
      child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Wrap(children: [
          TextButton.icon(
            style: item.gotIt ? TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10)) : style,
            onPressed: () => state.setGotIt(id, !item.gotIt),
            icon: Icon(item.gotIt ? Icons.check_circle : Icons.check_circle_outline, size: 21),
            label: Text('Got it', style: item.gotIt ? const TextStyle(fontWeight: FontWeight.w700) : null),
          ),
          if (state.canAsk)
            TextButton.icon(
              style: style,
              onPressed: () => openThread(context, item.post.conceptId, ask: true),
              icon: const Icon(Icons.chat_bubble_outline, size: 19),
              label: const Text('Ask'),
            ),
        ]),
        Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            tooltip: 'Save',
            onPressed: () => state.toggleSave(id),
            icon: Icon(item.saved ? Icons.bookmark : Icons.bookmark_border, color: item.saved ? scheme.primary : null),
          ),
          IconButton(tooltip: 'Share', onPressed: () => shareText(postAsText(item)), icon: const Icon(Icons.ios_share, size: 22)),
        ]),
      ]),
    );
  }
}

/// "3 more in this thread".
class ThreadLink extends StatelessWidget {
  const ThreadLink(this.item, {super.key});
  final FeedItem item;

  @override
  Widget build(BuildContext context) => item.others == 0
      ? const SizedBox(height: 8)
      : Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
            child: TextButton(
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10)),
              onPressed: () => openThread(context, item.post.conceptId),
              child: Text('${item.others} more in this thread'),
            ),
          ),
        );
}

/// A picture made of words or boxes: rounded, coloured, white on dark in both themes.
class ColourCard extends StatelessWidget {
  const ColourCard({super.key, required this.colour, required this.child, this.padding = const EdgeInsets.all(20), this.minHeight = 0, this.top});
  final Color colour;
  final Widget child;

  /// Goes edge to edge above [child]; the card is then as tall as it needs.
  final Widget? top;
  final EdgeInsets padding;
  final double minHeight;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: feedSide),
        child: Theme(
          data: onCardTheme(context),
          child: Material(
            color: colour,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              ?top,
              Container(constraints: BoxConstraints(minHeight: top == null ? minHeight : 0), padding: padding, child: child),
            ]),
          ),
        ),
      );
}

/// Two quick taps mean "Got it", with a tick over the picture.
class DoubleTapGotIt extends StatefulWidget {
  const DoubleTapGotIt(this.item, {super.key, required this.child});
  final FeedItem item;
  final Widget child;

  @override
  State<DoubleTapGotIt> createState() => _DoubleTapGotItState();
}

class _DoubleTapGotItState extends State<DoubleTapGotIt> with SingleTickerProviderStateMixin {
  late final _tick = AnimationController(vsync: this, duration: const Duration(milliseconds: 750));

  @override
  void dispose() {
    _tick.dispose();
    super.dispose();
  }

  void _gotIt() {
    HapticFeedback.lightImpact();
    _tick.forward(from: 0);
    if (!widget.item.gotIt) AppScope.of(context).setGotIt(widget.item.post.id, true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onDoubleTap: _gotIt,
      child: Stack(alignment: Alignment.center, children: [
        widget.child,
        IgnorePointer(
          child: AnimatedBuilder(
            animation: _tick,
            builder: (_, child) {
              final v = _tick.value;
              if (v == 0 || v == 1) return const SizedBox();
              return Opacity(opacity: v < 0.7 ? 1 : (1 - v) / 0.3, child: Transform.scale(scale: Curves.elasticOut.transform((v / 0.6).clamp(0, 1)), child: child));
            },
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.primary),
              child: Icon(Icons.check, size: 52, color: scheme.onPrimary),
            ),
          ),
        ),
      ]),
    );
  }
}

/// A carousel on its coloured card, with dots.
class SlideCards extends StatefulWidget {
  const SlideCards(this.slides, {super.key, required this.colour});
  final List<Slide> slides;
  final Color colour;

  @override
  State<SlideCards> createState() => _SlideCardsState();
}

class _SlideCardsState extends State<SlideCards> {
  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColourCard(
        colour: widget.colour,
        padding: const EdgeInsets.fromLTRB(0, 16, 0, 12),
        child: Column(children: [
          SizedBox(
            height: 190 + MediaQuery.textScalerOf(context).scale(16) * 1.35 * 4 + 10,
            child: PageView(
              controller: _controller,
              onPageChanged: (i) => setState(() => _page = i),
              children: [
                for (final s in widget.slides)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(children: [
                      if (s.diagram != null) Expanded(child: DiagramView(s.diagram!, height: 190)) else const Spacer(),
                      const SizedBox(height: 10),
                      Builder(
                        builder: (context) => Text(s.caption,
                            textAlign: TextAlign.center,
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            style: s.diagram == null
                                ? Theme.of(context).textTheme.titleLarge!.copyWith(fontWeight: FontWeight.w700, height: 1.3)
                                : Theme.of(context).textTheme.bodyLarge!.copyWith(height: 1.35)),
                      ),
                      if (s.diagram == null) const Spacer(),
                    ]),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < widget.slides.length; i++)
              Container(
                width: i == _page ? 16 : 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(color: i == _page ? Colors.white : Colors.white38, borderRadius: BorderRadius.circular(3)),
              ),
          ]),
        ]),
      );
}
