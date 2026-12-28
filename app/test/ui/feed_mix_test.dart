import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/ui/feed_mix.dart';

List<String> _p(int from, int to) => [for (var i = from; i <= to; i++) 'p$i'];

void main() {
  String text(List<FeedSlot> slots) => slots.map((s) => s.id).join(' ');

  test('posts, with a check after the first post, a reel then every 3 posts, a strip every 6', () {
    final slots = FeedMix().arrange(posts: _p(1, 8), checks: ['q1', 'q2'], reels: ['r1', 'r2', 'r3'], topicOf: (_) => 'topic');
    expect(text(slots), 'p1 r1 q1 p2 p3 p4 r2 q2 p5 p6 topic p7 r3 p8');
  });

  test('something new never lands above the place the reader has reached', () {
    final mix = FeedMix()..arrange(posts: _p(1, 10));
    mix.built(5);
    final before = text(mix.arrange(posts: _p(1, 10)));
    final after = mix.arrange(posts: _p(1, 12), checks: ['q1'], reels: ['r1', 'r2'], topicOf: (_) => 'topic');
    expect(text(after.take(6).toList()), text(mix.arrange(posts: _p(1, 12), checks: ['q1'], reels: ['r1', 'r2'], topicOf: (_) => 'topic').take(6).toList()));
    expect(before, startsWith(text(after.take(6).toList())));
    expect(after[6].kind, isNot(SlotKind.post));
    expect(after.map((s) => s.id), containsAll(['q1', 'r1', 'r2', 'topic', 'p11', 'p12']));
  });

  test('the order stays when nothing changes', () {
    final mix = FeedMix();
    final a = text(mix.arrange(posts: _p(1, 9), checks: ['q1'], reels: ['r1', 'r2'], topicOf: (_) => 't'));
    mix.built(3);
    expect(text(mix.arrange(posts: _p(1, 9), checks: ['q1'], reels: ['r1', 'r2'], topicOf: (_) => 't')), a);
  });

  test('a rewritten post takes the old one’s place', () {
    final mix = FeedMix()..arrange(posts: _p(1, 5), reels: ['r1']);
    mix.built(4);
    expect(text(mix.arrange(posts: ['p1', 'p2', 'new', 'p4', 'p5'], reels: ['r1'])), 'p1 r1 p2 new p4 p5');
    expect(text(mix.arrange(posts: ['first', 'p2', 'new', 'p4', 'p5'], reels: ['r1'])), 'first r1 p2 new p4 p5');
  });

  test('a post that goes away leaves no hole and new ones still join below', () {
    final mix = FeedMix()..arrange(posts: _p(1, 6));
    mix.built(3);
    final slots = mix.arrange(posts: ['p1', 'p3', 'p4', 'p5', 'p6'], checks: ['q1']);
    expect(text(slots), 'p1 p3 p4 q1 p5 p6');
  });

  test('a watched reel keeps its place but is not given a new one', () {
    final mix = FeedMix()..arrange(posts: _p(1, 4), reels: ['r1']);
    expect(text(mix.arrange(posts: _p(1, 4), reels: ['r1'], newReels: {})), 'p1 r1 p2 p3 p4');
    mix.reset();
    expect(text(mix.arrange(posts: _p(1, 4), reels: ['r1'], newReels: {})), 'p1 p2 p3 p4');
  });

  test('only reels, or only checks, are still a feed; nothing is an empty one', () {
    expect(text(FeedMix().arrange(posts: [], reels: ['r1', 'r2'])), 'r1 r2');
    expect(text(FeedMix().arrange(posts: [], checks: ['q1', 'q2'])), 'q1 q2');
    expect(FeedMix().arrange(posts: []), isEmpty);
  });

  group('pictures', () {
    // "a2" is a picture of idea a; post "p1" teaches idea 1.
    String? idea(String id) => id.startsWith('p') ? id.substring(1) : id.split('-').last;

    test('one after every second post, right after the lesson it belongs to if it can be', () {
      expect(text(FeedMix().arrange(posts: _p(1, 6), pictures: ['x-4', 'y-2', 'z-0'], ideaOf: idea)), 'p1 p2 y-2 p3 p4 x-4 p5 p6 z-0');
    });

    test('never before its lesson', () {
      final slots = FeedMix().arrange(posts: _p(1, 5), pictures: ['x-5'], ideaOf: idea);
      expect(text(slots), 'p1 p2 p3 p4 p5 x-5');
    });

    test('stand between two posts, not next to a reel or a check', () {
      final slots = FeedMix().arrange(posts: _p(1, 9), reels: ['r1', 'r2', 'r3'], checks: ['q1'], pictures: ['a-0', 'b-0', 'c-0'], ideaOf: idea);
      final kinds = slots.map((s) => s.kind).toList();
      for (final (i, k) in kinds.indexed) {
        if (k == SlotKind.picture && i + 1 < kinds.length && slots.skip(i).any((s) => s.kind == SlotKind.post)) {
          expect((kinds[i - 1], kinds[i + 1]), (SlotKind.post, SlotKind.post), reason: text(slots));
        }
      }
    });

    test('left over ones follow the last post, and mix with new posts when these come', () {
      final mix = FeedMix();
      final all = ['a-0', 'b-0', 'c-0', 'd-0'];
      expect(text(mix.arrange(posts: _p(1, 2), pictures: all, ideaOf: idea)), 'p1 p2 a-0 b-0 c-0 d-0');
      mix.built(3); // p1 p2 a b have been drawn: they stay
      expect(text(mix.arrange(posts: _p(1, 6), pictures: all, ideaOf: idea)), 'p1 p2 a-0 b-0 p3 p4 c-0 p5 p6 d-0');
    });

    test('alone they are a feed', () {
      expect(text(FeedMix().arrange(posts: [], pictures: ['a-0', 'b-0'], ideaOf: idea)), 'a-0 b-0');
    });

    test('that come late never land above the reader', () {
      final mix = FeedMix()..arrange(posts: _p(1, 6), ideaOf: idea);
      mix.built(3);
      expect(text(mix.arrange(posts: _p(1, 6), pictures: ['a-0', 'b-0'], ideaOf: idea)), 'p1 p2 p3 p4 a-0 p5 p6 b-0');
    });

    test('the order stays when nothing changes', () {
      final mix = FeedMix();
      List<FeedSlot> run() => mix.arrange(posts: _p(1, 7), reels: ['r1', 'r2'], checks: ['q1'], pictures: ['a-0', 'b-3', 'c-9'], ideaOf: idea, topicOf: (_) => 't');
      final first = text(run());
      mix.built(4);
      expect(text(run()), first);
    });
  });
}
