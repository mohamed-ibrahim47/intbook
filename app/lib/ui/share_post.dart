import 'package:share_plus/share_plus.dart';

import '../app/app_state.dart';
import '../core/post.dart';
import 'markdown_lite.dart';
import 'picture_card.dart' show placeOfPicture;

/// Opens the phone's share sheet. Replaced in tests.
Future<void> defaultShareText(String text) async => SharePlus.instance.share(ShareParams(text: text));
Future<void> Function(String) shareText = defaultShareText;

/// A post as plain text for another app: title, text, and the pages it comes from.
String postAsText(FeedItem item) {
  final p = item.post;
  final place = p.picture == null ? item.pages : placeOfPicture(item);
  final from = p.kind == PostKind.history
      ? [for (final l in p.links) l.url].join('\n')
      : '— ${item.bookTitle}${place.isEmpty ? '' : ', $place'}';
  return [
    // Sharing a guess that is still open must not tell the answer.
    if (p.kind == PostKind.figure && p.quiz != null && item.answered == null) p.quiz!.question else ...[p.title, plainText(p.body)],
    for (final (i, s) in p.slides.indexed) '${i + 1}. ${s.caption}',
    if (p.kind != PostKind.figure) // there the text already says it
      for (final (i, s) in p.scenes.indexed) '${i + 1}. ${s.caption}',
    from,
  ].where((s) => s.trim().isNotEmpty).join('\n\n');
}
