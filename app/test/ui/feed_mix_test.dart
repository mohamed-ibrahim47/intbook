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
}
