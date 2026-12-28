import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/book_figures.dart';
import '../core/post.dart';
import 'app_scope.dart';
import 'book_page_screen.dart';
import 'more_text.dart';
import 'post_card.dart';
import 'post_parts.dart';
import 'quiz_card.dart';
import 'reel_card.dart';

/// The card of any post but a quick check, which is tied to its idea and not to a place in a list.
Widget cardOf(FeedItem item) {
  final p = item.post;
  if (p.kind == PostKind.reel || p.scenes.isNotEmpty) return ReelCard(item);
  return p.kind == PostKind.figure ? PictureCard(item) : PostCard(item);
}

/// A picture of the book, edge to edge on white as it is printed. A tap opens its page, unless that would give an
/// answer away.
class PictureFrame extends StatelessWidget {
  const PictureFrame(this.figure, {super.key, this.onTap, this.maxHeight = 460, this.label});
  final PostFigure figure;
  final VoidCallback? onTap;
  final double maxHeight;

  /// Read out instead of the caption.
  final String? label;

  /// A small drawing is not blown up further than this over its printed size.
  static const _most = 1.7;
  static const _pad = 12.0;

  @override
  Widget build(BuildContext context) => Semantics(
        button: onTap != null,
        image: true,
        label: label ?? figure.caption,
        hint: onTap == null ? null : 'Opens this page of the book',
        child: Material(
          color: Colors.white,
          child: InkWell(
            onTap: onTap,
            // The size is known before the image is read, so nothing moves while it loads.
            child: LayoutBuilder(builder: (_, box) {
              final width = min(box.maxWidth - 2 * _pad, figure.printedWidth * _most);
              final height = min(maxHeight - 2 * _pad, width * figure.height / figure.width);
              return SizedBox(
                height: height + 2 * _pad,
                child: Center(
                  child: SizedBox(
                    width: width,
                    height: height,
                    child: Image.file(File(figure.path),
                        fit: BoxFit.contain, filterQuality: FilterQuality.medium, excludeFromSemantics: true, errorBuilder: (_, _, _) => const SizedBox()),
                  ),
                ),
              );
            }),
          ),
        ),
      );
}

/// "Figure 5-1, p. 113", the page number on one line with its "p.".
String placeOfPicture(FeedItem item) {
  final p = item.post.picture!;
  return ['${pictureName(p.type)} ${p.number}', item.pages.replaceFirst('p. ', 'p.\u00A0')].where((s) => s.isNotEmpty).join(', ');
}

/// A picture post: the picture, its caption as the title, and what the book says about it.
class PictureCard extends StatelessWidget {
  const PictureCard(this.item, {super.key});
  final FeedItem item;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PostHeader(item),
        const SizedBox(height: 10),
        PictureBody(item),
        PostActions(item),
        ThreadLink(item),
      ]);
}

/// The post without its header and buttons (threads have their own).
class PictureBody extends StatelessWidget {
  const PictureBody(this.item, {super.key, this.whole = false});
  final FeedItem item;

  /// All of the text; the feed shows its start and "more".
  final bool whole;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final p = item.post;
    final figure = AppScope.of(context).figureOf(p);
    final quiz = p.quiz;
    final open = quiz == null || item.answered != null;
    final said = [for (final s in p.body.split('\n\n')) if (s.trim().isNotEmpty) '“${s.trim()}”'].join('\n\n');
    final titleStyle = theme.textTheme.titleMedium!.copyWith(fontSize: 19, height: 1.25, fontWeight: FontWeight.w700);
    Widget side(Widget child, {double top = 0}) => Padding(padding: EdgeInsets.fromLTRB(feedSide, top, feedSide, 0), child: child);
    final picture = figure == null
        ? const SizedBox()
        : PictureFrame(figure, onTap: open ? () => openBookPage(context, item) : null, label: open ? null : 'A picture from the book');
    return Directionality(
      textDirection: TextDirection.ltr, // the book's own words
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (quiz != null) ...[
          side(Text(quiz.question, style: titleStyle)),
          const SizedBox(height: 12),
          picture,
          side(PollOptions(quiz, picked: item.answered, onPick: (i) => AppScope.of(context).answerGuess(p.id, i)), top: 14),
          if (open)
            side(Text(
                '${item.answered == quiz.answer ? 'Right.' : 'Not quite.'} ${placeOfPicture(item)}',
                style: theme.textTheme.titleSmall!.copyWith(color: item.answered == quiz.answer ? scheme.primary : scheme.error, fontWeight: FontWeight.w700))),
        ] else ...[
          DoubleTapGotIt(item, child: picture),
          side(Text(p.title, style: titleStyle), top: 12),
        ],
        if (open && said.isNotEmpty) side(whole ? PlainText(said) : MoreText(said, id: p.id, plain: true), top: 6),
      ]),
    );
  }

}
