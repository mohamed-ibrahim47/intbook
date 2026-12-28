import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../app/book_figures.dart';
import 'book_page_screen.dart';
import 'post_parts.dart';

/// A figure from the book under a post: on white, as it is printed, with the book's caption. A tap opens its page.
class BookFigureCard extends StatelessWidget {
  const BookFigureCard(this.item, this.figure, {super.key});
  final FeedItem item;
  final PostFigure figure;

  /// Tall figures are fitted into this; the page shows them in full.
  static const maxHeight = 380.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Directionality(
      textDirection: TextDirection.ltr, // the book's own words
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: feedSide),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(
            button: true,
            image: true,
            label: figure.caption,
            hint: 'Opens this page of the book',
            child: Material(
              color: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: theme.colorScheme.outlineVariant)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => openBookPage(context, item, unit: figure.unit),
                // The size is known before the image is read, so the post doesn't grow while it loads.
                child: LayoutBuilder(
                  builder: (_, box) => SizedBox(
                    height: min(maxHeight, (box.maxWidth - 16) * figure.height / figure.width + 16),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Image.file(File(figure.path), fit: BoxFit.contain, excludeFromSemantics: true, errorBuilder: (_, _, _) => const SizedBox()),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          // "p. 153" stays on one line.
          Text([figure.caption, figure.page.replaceFirst('p. ', 'p.\u00A0')].where((s) => s.isNotEmpty).join(' · '),
              maxLines: 3, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall!.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ]),
      ),
    );
  }
}
