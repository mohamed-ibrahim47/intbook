import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/book_pictures.dart';
import 'package:intbook/core/concept_map.dart';
import 'package:intbook/core/feed_pack.dart';
import 'package:intbook/core/picture_posts.dart';
import 'package:intbook/core/post.dart';

Concept _idea(String name, List<int> units, [String summary = '']) =>
    Concept(id: 'k:$name', bookId: 'k', key: name, name: name, summary: summary, units: units);

BookPicture _fig(int unit, String number, String title, [PictureType type = PictureType.figure]) =>
    BookPicture(unit: unit, type: type, number: number, title: title);

const _said = ['Figure 5-1 shows one write on its way.', 'The leader keeps it in its log.', 'Each follower asks for it.'];

void main() {
  group('the idea of a picture', () {
    final ideas = [
      _idea('Partition', [4, 5]),
      _idea('Leader replica', [5, 6], 'One copy takes every write.'),
      _idea('Consumer group', [9]),
    ];

    test('is the one taught on its page; of several, the one that shares its words', () {
      expect(ideaOf(_fig(5, '5-1', 'The leader and its followers'), ideas)?.name, 'Leader replica');
      expect(ideaOf(_fig(5, '5-2', 'A partition is a log'), ideas)?.name, 'Partition');
      expect(ideaOf(_fig(4, '4-2', 'Something else'), ideas)?.name, 'Partition');
    });

    test('is else the last one taught before it, never a later one', () {
      expect(ideaOf(_fig(8, '5-4', 'x'), ideas)?.name, 'Leader replica');
      expect(ideaOf(_fig(2, '4-1', 'x'), ideas), isNull);
    });
  });

  group('a guess', () {
    final others = [
      _fig(20, '7-1', 'A reader that joins a group'),
      _fig(6, '5-2', 'A leader that is being replaced'),
      _fig(6, '5-3', 'One write copied to three followers'), // too close to the right one
      _fig(7, '5-4', 'Offsets'), // says too little
      _fig(5, '5-1', 'What each setting can lose', PictureType.table),
      _fig(5, '5-1', 'One write, copied to two followers'),
      _fig(9, '6-1', 'How a log is cut into segments'),
    ];

    test('has the caption and two others of the same book, the nearest ones', () {
      final q = guessFor(_fig(5, '5-1', ''), 'One write, copied to two followers', others)!;
      expect(q.options, unorderedEquals(['One write, copied to two followers', 'A leader that is being replaced', 'How a log is cut into segments']));
      expect(q.options[q.answer], 'One write, copied to two followers');
    });

    test('the right one does not always stand in the same place', () {
      final places = {for (var u = 0; u < 6; u++) guessFor(_fig(u, '5-1', ''), 'One write, copied to two followers', others)!.answer};
      expect(places, {0, 1, 2});
    });

    test('is not made of tables or code, a long or empty caption, or too few others', () {
      expect(guessFor(_fig(5, '5-1', '', PictureType.table), 'What each setting can lose', others), isNull);
      expect(guessFor(_fig(5, '5-1', ''), 'Offsets', others), isNull);
      expect(guessFor(_fig(5, '5-1', ''), 'word ' * 30, others), isNull);
      expect(guessFor(_fig(5, '5-1', ''), 'One write, copied to two followers', others.take(1)), isNull);
    });
  });

  group('the post', () {
    Post make({String caption = 'Figure 5-1. One write, copied to two followers. The dark box is the leader.', List<String> said = _said, PictureForm form = PictureForm.post, List<BookPicture> others = const []}) =>
        picturePost(
            id: 'x', picture: _fig(112, '5-1', ''), caption: caption, about: said.isEmpty ? null : (unit: 111, sentences: said), form: form, others: others,
            concept: _idea('Leader replica', [112]), at: DateTime.utc(2026, 12, 28));

    test('has the caption as its title and the book’s own words under it', () {
      final p = make();
      expect((p.kind, p.title), (PostKind.figure, 'One write, copied to two followers'));
      expect(p.body, 'The dark box is the leader.\n\n${_said.join(' ')}');
      expect((p.citations.single.unit, p.citations.single.quote), (111, _said.join(' ')));
      expect((p.quiz, p.scenes.length, p.picture), (null, 0, _fig(112, '5-1', '')));
      expect(Post.fromJson(p.toJson()), p);
    });

    test('with no words in the caption is called by its number', () {
      expect(make(caption: 'Figure 5-1').title, 'Figure 5-1');
      expect(make(caption: 'Figure 5-1. A log', said: const []).citations, isEmpty);
    });

    test('as a reel says one sentence at a time', () {
      final p = make(form: PictureForm.reel);
      expect(p.scenes.map((s) => s.narration), _said);
    });

    test('that can be no reel or guess stays a post', () {
      expect(canBe(PictureForm.reel, _fig(1, '5-1', ''), 'A log', const ['Figure 5-1 shows a log that only ever grows at its end.'], const []), isFalse);
      expect(canBe(PictureForm.guess, _fig(1, '5-1', ''), 'A log', _said, const []), isFalse);
      expect(canBe(PictureForm.reel, _fig(1, '5-1', ''), 'A log', _said, const []), isTrue);
    });

    test('names its picture, or it is refused', () {
      final j = {...make().toJson()}..remove('picture');
      expect(() => Post.fromJson(j), throwsA(isA<FeedPackError>()));
      expect(() => Post.fromJson({...make().toJson(), 'picture': {'unit': 'x'}}), throwsA(isA<FeedPackError>()));
    });
  });

  test('of four pictures two are posts, one a guess and one a reel; a missed turn is made up for', () {
    final made = <PictureForm>[];
    for (var i = 0; i < 12; i++) {
      final want = nextForm(all: made.length, guesses: made.where((f) => f == PictureForm.guess).length, reels: made.where((f) => f == PictureForm.reel).length);
      made.add(i == 2 ? PictureForm.post : want); // the third could be no guess
    }
    expect(made.take(4), [PictureForm.post, PictureForm.post, PictureForm.post, PictureForm.guess]);
    expect(made.where((f) => f == PictureForm.guess), hasLength(3));
    expect(made.where((f) => f == PictureForm.reel).length, inInclusiveRange(2, 3));
  });
}
