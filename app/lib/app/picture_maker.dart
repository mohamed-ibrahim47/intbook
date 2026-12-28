import '../core/book_pictures.dart';
import '../core/concept_map.dart';
import '../core/picture_posts.dart';
import '../core/post.dart';
import '../core/text_unit.dart';
import '../data/repository.dart';
import '../engine/feed_filler.dart' show feedKinds;
import 'book_figures.dart';

/// Makes posts of the pictures in the books, one at a time, for ideas that have their lesson. No AI request, and
/// nothing leaves the phone.
class PictureMaker {
  PictureMaker({required this.repo, required this.figures, required this.now});
  final Repository repo;
  final BookFigures figures;
  final DateTime Function() now;

  /// `book#chapter` → its pictures and the idea each belongs to.
  final _chapters = <String, List<({BookPicture picture, String? idea})>>{};

  /// Pictures whose book could not be read; the next start tries them again.
  final _broken = <String>{};

  static String idOf(String bookId, BookPicture p) => 'fig:$bookId:${p.unit}:${p.type.name}${p.number}';

  /// Makes posts as long as [goOn] says so. False when there is no picture left. [first]: ideas whose lesson still
  /// waits in the feed, so the picture comes with it. [books]: those not paused.
  Future<bool> make({
    required List<String> first,
    required Set<String> books,
    required Future<String?> Function(String bookId) file,
    required Set<String> Function() taken,
    required bool Function() goOn,
    required Future<void> Function(Post post, PostFigure figure) onMade,
  }) async {
    final map = await repo.loadMap();
    final ideas = [
      for (final id in {...first, ...await repo.conceptsInTaughtOrder(feedKinds)})
        if (map.concepts[id] case final c? when books.contains(c.bookId)) c
    ];
    final before = await repo.picturePosts();
    var (all, guesses, reels) = (before.ids.length, before.guesses, before.reels);
    final tried = await repo.settingsUnder('figure:fig:');
    final done = {...before.ids, ..._broken, for (final e in tried.entries) if (e.value.isNotEmpty) 'fig:${e.key}'};
    while (goOn()) {
      // Ideas take turns: the one that has had the fewest pictures so far, the first of them.
      ({Concept idea, BookPicture picture})? next;
      var fewest = 1 << 30;
      for (final idea in ideas) {
        final own = await _picturesOf(map, idea);
        final left = own.where((p) => !done.contains(idOf(idea.bookId, p))).toList();
        if (left.isEmpty || own.length - left.length >= fewest) continue;
        fewest = own.length - left.length;
        next = (idea: idea, picture: left.first);
        if (fewest == 0) break;
      }
      if (next == null) return false;
      final (:idea, :picture) = next;
      final id = idOf(idea.bookId, picture);
      done.add(id);
      if (taken().contains(figures.pathOf(idea.bookId, picture))) continue; // a lesson shows it
      final path = await file(idea.bookId);
      if (path == null) {
        ideas.removeWhere((c) => c.bookId == idea.bookId);
        continue;
      }
      final pages = <int, TextUnit>{
        for (final i in [picture.unit - 1, picture.unit, picture.unit + 1])
          i: ?await repo.unit(idea.bookId, i)
      };
      final about = aboutPicture(picture, pages);
      if (picture.title.isEmpty && about == null) continue; // a picture nobody could make sense of
      final PostFigure? figure;
      try {
        figure = await figures.keep(id, idea.bookId, picture, path, fits: (c) => picture.type == PictureType.figure || c.height <= c.width * 1.3);
      } on Object {
        _broken.add(id);
        continue;
      }
      if (figure == null) continue;
      final others = [for (final e in _chapters.entries) if (e.key.startsWith('${idea.bookId}#')) for (final p in e.value) p.picture];
      final title = splitCaption(captionOf(figure.caption)?.title ?? '').title;
      final wanted = nextForm(all: all, guesses: guesses, reels: reels);
      final form = canBe(wanted, picture, title, about?.sentences ?? const [], others) ? wanted : PictureForm.post;
      final post = picturePost(id: id, picture: picture, caption: figure.caption, about: about, form: form, others: others, concept: idea, at: now());
      await repo.savePosts([post]);
      all++;
      if (form == PictureForm.guess) guesses++;
      if (form == PictureForm.reel) reels++;
      await onMade(post, figure);
    }
    return true;
  }

  Future<List<BookPicture>> _picturesOf(ConceptMap map, Concept idea) async {
    final out = <BookPicture>[];
    final seen = <int>{};
    for (final c in await _chaptersOf(idea.bookId)) {
      if (!seen.add(c.index) || !idea.units.any((u) => u >= c.firstUnit && u <= c.lastUnit)) continue;
      for (final p in _chapters['${idea.bookId}#${c.index}'] ??= await _read(map, idea.bookId, c)) {
        if (p.idea == idea.id) out.add(p.picture);
      }
    }
    return out;
  }

  final _bookChapters = <String, List<Chapter>>{};
  Future<List<Chapter>> _chaptersOf(String bookId) async => _bookChapters[bookId] ??= await repo.chapters(bookId);

  Future<List<({BookPicture picture, String? idea})>> _read(ConceptMap map, String bookId, Chapter c) async {
    final ideas = [for (final i in map.concepts.values) if (i.bookId == bookId && i.units.any((u) => u >= c.firstUnit && u <= c.lastUnit)) i];
    final out = <({BookPicture picture, String? idea})>[];
    // Page by page: each read lets the feed draw a frame in between.
    for (var i = c.firstUnit; i <= c.lastUnit; i++) {
      final page = await repo.unit(bookId, i);
      if (page == null) continue;
      for (final p in picturesOn(page)) {
        out.add((picture: p, idea: ideaOf(p, ideas)?.id));
      }
    }
    return out;
  }

  /// Another library was put in place.
  void forget() {
    _chapters.clear();
    _bookChapters.clear();
    _broken.clear();
  }
}
