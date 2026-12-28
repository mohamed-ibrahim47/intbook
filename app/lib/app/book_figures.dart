import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../core/book_pictures.dart';
import '../core/chapter_names.dart';
import '../core/figure_match.dart';
import '../core/post.dart';
import '../core/text_unit.dart';
import '../data/repository.dart';
import '../import/figure_cutter.dart';

/// A book's own figure under a post.
class PostFigure {
  const PostFigure({required this.path, required this.width, required this.height, required this.caption, required this.unit, required this.page});

  /// The image on this phone.
  final String path;
  final int width, height;
  final String caption;

  /// Images are cut at three pixels a point (see the cutter), a wide one at less.
  double get printedWidth => width / 3;

  /// Where it stands in the book: the unit, and its label ("p. 153").
  final int unit;
  final String page;
}

/// Finds the figure of each post once and keeps it: a small image in [dir], and a note in the settings
/// (`figure:<post>`). No AI request, nothing leaves the phone.
class BookFigures {
  BookFigures({required this.repo, required this.dir, required this.cutter});
  final Repository repo;
  final Directory dir;
  final FigureCutter cutter;

  /// Raised when figures are found in a better way, so every post is looked at again.
  static const _version = 1;
  static const _none = '$_version';

  /// What is known: post → its figure, or null when it has none. A figure whose image is gone (the library came
  /// from another phone) is not in it.
  Future<Map<String, PostFigure?>> known() async {
    final out = <String, PostFigure?>{};
    for (final e in (await repo.settingsUnder('figure:')).entries) {
      if (e.value == _none) {
        out[e.key] = null;
        continue;
      }
      try {
        final j = jsonDecode(e.value);
        if (j is! Map || j['v'] != _version) continue;
        final path = p.join(dir.path, p.basename(j['file'] as String));
        if (!File(path).existsSync()) continue;
        out[e.key] = PostFigure(path: path, width: j['w'] as int, height: j['h'] as int, caption: j['caption'] as String, unit: j['unit'] as int, page: j['page'] as String);
      } on Object {
        continue; // unreadable: looked for again
      }
    }
    return out;
  }

  /// Looks for [post]'s figure and remembers the answer. [taken]: images other posts already show, so the same
  /// figure doesn't come by twice.
  Future<PostFigure?> find(Post post, String conceptName, String bookPath, {Set<String> taken = const {}}) async {
    if (post.picture case final own?) return keep(post.id, post.bookId, own, bookPath);
    final pages = <int, TextUnit>{};
    for (final c in post.citations) {
      for (final i in [c.unit - 1, c.unit, c.unit + 1]) {
        if (!pages.containsKey(i)) {
          if (await repo.unit(post.bookId, i) case final u?) pages[i] = u;
        }
      }
    }
    final ref = takesFigure(post) ? figureFor(post, conceptName, pages) : null;
    final picture = ref == null ? null : BookPicture(unit: ref.unit, type: PictureType.figure, number: ref.number);
    if (picture == null || taken.contains(pathOf(post.bookId, picture))) {
      await repo.setSetting('figure:${post.id}', _none);
      return null;
    }
    return keep(post.id, post.bookId, picture, bookPath);
  }

  /// Ids and numbers come from files (an imported library, a book), so only letters and digits get into the name.
  String _name(String bookId, BookPicture p) =>
      '${_plain(bookId)}-${p.unit}-${p.type == PictureType.figure ? '' : '${p.type.name}-'}${_plain(p.number)}.png';
  static String _plain(String s) => s.replaceAll(RegExp('[^A-Za-z0-9]'), '_');

  /// Where the image of [picture] is, or would be.
  String pathOf(String bookId, BookPicture picture) => p.join(dir.path, _name(bookId, picture));

  /// Cuts [picture] out of the book and keeps it as the figure of [postId]; null when it can't be cut cleanly, or
  /// doesn't pass [fits].
  Future<PostFigure?> keep(String postId, String bookId, BookPicture picture, String bookPath, {bool Function(CutFigure)? fits}) async {
    // Written before the page is touched: one that takes the app down is not tried at every start.
    await repo.setSetting('figure:$postId', _none);
    final CutFigure? cut;
    try {
      cut = await cutter.cut(bookPath, picture);
    } on Object {
      await repo.setSetting('figure:$postId', ''); // nothing known: looked for again at the next start
      rethrow;
    }
    if (cut == null || !(fits?.call(cut) ?? true)) return null;
    dir.createSync(recursive: true);
    final path = pathOf(bookId, picture);
    await File(path).writeAsBytes(cut.image, flush: true);
    final page = place((await repo.unit(bookId, picture.unit))?.label ?? '');
    final out = PostFigure(path: path, width: cut.width, height: cut.height, caption: cut.caption, unit: picture.unit, page: page);
    await repo.setSetting('figure:$postId',
        jsonEncode({'v': _version, 'file': p.basename(path), 'w': out.width, 'h': out.height, 'caption': out.caption, 'unit': out.unit, 'page': out.page}));
    return out;
  }
}
