import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/feed_pack.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';

final t0 = DateTime.utc(2026, 12, 11, 9);
const cite = [Citation(bookId: 'k', unit: 3, quote: 'a leader replicates the log')];
const diagram = {
  'nodes': [
    {'id': 'l', 'label': 'Leader'},
    {'id': 'f', 'label': 'Follower'}
  ],
  'edges': [
    {'from': 'l', 'to': 'f', 'label': 'log'},
    {'from': 'l', 'to': 'ghost'}
  ],
  'highlight': ['l', 'ghost'],
};

Post post(PostKind kind, {List<Slide> slides = const [], List<ReelScene> scenes = const [], Quiz? quiz}) => Post(
      id: 'k:leader#${kind.name}',
      conceptId: 'k:leader',
      bookId: 'k',
      kind: kind,
      language: 'en',
      source: SourceLabel.book,
      citations: cite,
      title: 'Leaders',
      body: 'One node takes writes.\n```\nproduce()\n```',
      slides: slides,
      scenes: scenes,
      quiz: quiz,
      adds: false,
      createdAt: t0,
    );

void main() {
  test('every kind round-trips through JSON', () {
    final d = Diagram.fromJson(diagram);
    final posts = [
      post(PostKind.text),
      post(PostKind.carousel, slides: [Slide(caption: 'one', diagram: d), const Slide(caption: 'two')]),
      post(PostKind.quiz, quiz: const Quiz(question: 'Who takes writes?', options: ['Leader', 'Follower'], answer: 0, explanation: 'p. 4')),
      post(PostKind.reel, scenes: [ReelScene(caption: 'c', narration: 'n', diagram: d)]),
    ];
    for (final p in posts) {
      expect(Post.fromJson(p.toJson()), p, reason: p.kind.name);
    }
  });

  test('diagram drops edges and highlights that name unknown nodes', () {
    final d = Diagram.fromJson(diagram);
    expect(d.nodes.map((n) => n.id), ['l', 'f']);
    expect(d.edges, hasLength(1));
    expect(d.edges.single.label, 'log');
    expect(d.highlight, {'l'});
  });

  test('bad shapes throw FeedPackError', () {
    Map<String, Object?> j(PostKind k, Map<String, Object?> extra) => {...post(k).toJson(), ...extra};
    expect(() => Post.fromJson(j(PostKind.quiz, {'quiz': {'question': 'q', 'options': ['a', 'b'], 'answer': 2, 'explanation': ''}})),
        throwsA(isA<FeedPackError>()));
    expect(() => Post.fromJson(j(PostKind.quiz, {'quiz': null})), throwsA(isA<FeedPackError>()));
    expect(() => Post.fromJson(j(PostKind.carousel, {'slides': [{'caption': 'only one'}]})), throwsA(isA<FeedPackError>()));
    expect(() => Post.fromJson(j(PostKind.reel, {'scenes': []})), throwsA(isA<FeedPackError>()));
    expect(() => Post.fromJson(j(PostKind.text, {'kind': 'poem'})), throwsA(isA<FeedPackError>()));
    expect(() => Post.fromJson(j(PostKind.text, {'citations': 'x'})), throwsA(isA<FeedPackError>()));
  });

  test('posts file round-trips and checks the schema version', () {
    final ps = [post(PostKind.text)];
    final json = postsFileToJson('b1', ps);
    expect(json['batchId'], 'b1');
    expect(postsFileFromJson(json), ps);
    expect(() => postsFileFromJson({...json, 'schemaVersion': 2}), throwsA(isA<FeedPackError>()));
    expect(() => postsFileFromJson({...json, 'posts': 'x'}), throwsA(isA<FeedPackError>()));
  });
}
