import 'package:share_plus/share_plus.dart';

import '../app/app_state.dart';
import '../core/post.dart';
import 'markdown_lite.dart';

/// Opens the phone's share sheet. Replaced in tests.
Future<void> defaultShareText(String text) async => SharePlus.instance.share(ShareParams(text: text));
Future<void> Function(String) shareText = defaultShareText;

/// A post as plain text for another app: title, text, and the pages it comes from.
String postAsText(FeedItem item) {
  final p = item.post;
  final from = p.kind == PostKind.history
      ? [for (final l in p.links) l.url].join('\n')
      : '— ${item.bookTitle}${item.pages.isEmpty ? '' : ', ${item.pages}'}';
  return [
    p.title,
    plainText(p.body),
    for (final (i, s) in p.slides.indexed) '${i + 1}. ${s.caption}',
    for (final (i, s) in p.scenes.indexed) '${i + 1}. ${s.caption}',
    from,
  ].where((s) => s.trim().isNotEmpty).join('\n\n');
}
