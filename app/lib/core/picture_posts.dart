/// Posts made of a book's own pictures and its own words about them: no AI, no request.
library;

import 'book_pictures.dart';
import 'concept_map.dart';
import 'post.dart';
import 'text_unit.dart';
import 'words.dart';

/// How a picture comes by: with its text, as a question, or in a reel.
enum PictureForm { post, guess, reel }

const guessQuestion = 'What does this picture show?';

/// The form the next picture should take, so that of four two are posts, one is a guess and one a reel.
PictureForm nextForm({required int all, required int guesses, required int reels}) {
  if (guesses < (all + 2) ~/ 4) return PictureForm.guess;
  return reels < all ~/ 4 ? PictureForm.reel : PictureForm.post;
}

/// The idea [p] belongs to: one that is taught on its page (of several, the one that shares most words with the
/// caption), else the last one taught before it. [ideas] are those of its chapter.
Concept? ideaOf(BookPicture p, Iterable<Concept> ideas) {
  final words = wordsOf(p.title);
  Concept? best;
  var most = -1;
  for (final c in ideas) {
    if (!c.units.contains(p.unit)) continue;
    final score = 3 * wordsOf(c.name).intersection(words).length + wordsOf(c.summary).intersection(words).length;
    if (score > most) (best, most) = (c, score);
  }
  if (best != null) return best;
  for (final c in ideas) {
    for (final u in c.units) {
      if (u < p.unit && u > most) (best, most) = (c, u);
    }
  }
  return best;
}

/// Words enough to tell a picture by, and short enough for an answer.
bool _tells(String title) => title.length <= 90 && title.split(' ').length >= 3 && title.length >= 12;

bool _alike(String a, String b) {
  final x = wordsOf(a), y = wordsOf(b);
  return x.intersection(y).length * 2 >= (x.length < y.length ? x.length : y.length);
}

/// "What does this picture show?": the right caption and two others of the book, or null. [others] are pictures of
/// the same book.
Quiz? guessFor(BookPicture p, String title, Iterable<BookPicture> others) {
  if (p.type != PictureType.figure || !_tells(title)) return null;
  final near = [for (final o in others) if (o.type == PictureType.figure && o != p) o]
    ..sort((a, b) => (a.unit - p.unit).abs().compareTo((b.unit - p.unit).abs()));
  final options = [title];
  for (final o in near) {
    final t = splitCaption(o.title).title;
    if (!_tells(t) || options.any((x) => _alike(x, t))) continue;
    options.add(t);
    if (options.length == 3) break;
  }
  if (options.length < 3) return null;
  final at = p.unit % 3;
  options.insert(at, options.removeAt(0));
  return Quiz(question: guessQuestion, options: options, answer: at, explanation: '');
}

/// Whether a picture has what [form] needs: other captions for a guess, sentences to read for a reel.
bool canBe(PictureForm form, BookPicture p, String title, List<String> said, Iterable<BookPicture> others) => switch (form) {
      PictureForm.post => true,
      PictureForm.guess => guessFor(p, title, others) != null,
      PictureForm.reel => said.length > 1,
    };

/// The post about [picture]. [caption] is the whole caption as printed, [about] what the book says about it.
Post picturePost({
  required String id,
  required BookPicture picture,
  required String caption,
  required ({int unit, List<String> sentences})? about,
  required PictureForm form,
  required Iterable<BookPicture> others,
  required Concept concept,
  required DateTime at,
}) {
  final (:title, rest: more) = splitCaption(captionOf(caption)?.title ?? '');
  final rest = more.isEmpty || RegExp(r'[.?!)”"]$').hasMatch(more) ? more : '$more.';
  final said = about?.sentences.join(' ') ?? '';
  return Post(
    id: id,
    conceptId: concept.id,
    bookId: concept.bookId,
    kind: PostKind.figure,
    language: 'en', // the captions known here are English ones
    source: SourceLabel.book,
    citations: [if (about != null) Citation(bookId: concept.bookId, unit: about.unit, quote: said)],
    title: title.isEmpty ? caption.replaceFirst(RegExp(r'[.:]$'), '') : title,
    body: [rest, said].where((s) => s.isNotEmpty).join('\n\n'),
    scenes: form == PictureForm.reel ? [for (final s in about?.sentences ?? const <String>[]) ReelScene(caption: s, narration: s)] : const [],
    quiz: form == PictureForm.guess ? guessFor(picture, title, others) : null,
    picture: picture,
    createdAt: at,
  );
}
