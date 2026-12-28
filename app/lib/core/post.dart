/// Posts: what the feed and reels show (design §5.4). Every teaching post cites its book.
library;

import 'dart:convert';

import 'book_pictures.dart';
import 'feed_pack.dart';
import 'text_unit.dart';

/// [answer]: the book's answer to a question the reader asked (title = the question); only in its thread.
/// [figure]: a picture of the book with the book's own words, made on the phone. With a quiz it is a guess, with
/// scenes a reel; it stays one kind, so it never counts as a lesson or a reel the AI has written.
enum PostKind { text, carousel, quiz, reel, history, answer, figure }

enum SourceLabel { book, web, general }

T _enum<T extends Enum>(List<T> values, Object? name, String what) =>
    values.where((v) => v.name == name).firstOrNull ?? (throw FeedPackError('unknown $what "$name"'));

String _str(Map j, String k, {String? or}) {
  final v = j[k] ?? or;
  if (v is! String) throw FeedPackError('"$k" must be text');
  return v;
}

List<Map> _list(Object? v, String what) {
  if (v == null) return const [];
  if (v is! List || v.any((e) => e is! Map)) throw FeedPackError('"$what" must be a list of objects');
  return v.cast<Map>();
}

/// Compared by their JSON, so equality follows exactly what is stored.
mixin _JsonEquality {
  Map<String, Object?> toJson();
  @override
  bool operator ==(Object other) => other.runtimeType == runtimeType && jsonEncode((other as _JsonEquality).toJson()) == jsonEncode(toJson());
  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

class DiagramNode with _JsonEquality {
  const DiagramNode({required this.id, required this.label});
  final String id;
  final String label;
  @override
  Map<String, Object?> toJson() => {'id': id, 'label': label};
}

class DiagramEdge with _JsonEquality {
  const DiagramEdge({required this.from, required this.to, this.label});
  final String from;
  final String to;
  final String? label;
  @override
  Map<String, Object?> toJson() => {'from': from, 'to': to, if (label != null) 'label': label};
}

/// Boxes and arrows drawn by Flutter (never a generated image).
class Diagram with _JsonEquality {
  const Diagram({required this.nodes, required this.edges, this.highlight = const {}});

  final List<DiagramNode> nodes;
  final List<DiagramEdge> edges;
  final Set<String> highlight;

  /// Edges and highlights that name unknown nodes are dropped (model output is not trusted).
  factory Diagram.fromJson(Map j) {
    final nodes = <DiagramNode>[];
    for (final n in _list(j['nodes'], 'nodes')) {
      final id = _str(n, 'id');
      if (nodes.any((x) => x.id == id)) continue;
      nodes.add(DiagramNode(id: id, label: _str(n, 'label', or: id)));
    }
    final ids = {for (final n in nodes) n.id};
    return Diagram(
      nodes: nodes,
      edges: [
        for (final e in _list(j['edges'], 'edges'))
          if (ids.contains(e['from']) && ids.contains(e['to']))
            DiagramEdge(from: e['from'] as String, to: e['to'] as String, label: e['label'] is String ? e['label'] as String : null),
      ],
      highlight: {for (final h in (j['highlight'] is List ? j['highlight'] as List : const [])) if (ids.contains(h)) h as String},
    );
  }

  @override
  Map<String, Object?> toJson() => {
        'nodes': [for (final n in nodes) n.toJson()],
        'edges': [for (final e in edges) e.toJson()],
        'highlight': highlight.toList()..sort(),
      };
}

Diagram? _diagram(Object? v) => v is Map ? Diagram.fromJson(v) : null;

/// A text post's one diagram, or null when the model's is unusable: a bad drawing must not cost the post.
Diagram? postDiagram(Object? v) {
  try {
    final d = _diagram(v);
    return d == null || d.nodes.length < 2 ? null : d;
  } on FeedPackError {
    return null;
  }
}

class Slide with _JsonEquality {
  const Slide({required this.caption, this.diagram});
  final String caption;
  final Diagram? diagram;
  factory Slide.fromJson(Map j) => Slide(caption: _str(j, 'caption'), diagram: _diagram(j['diagram']));
  @override
  Map<String, Object?> toJson() => {'caption': caption, if (diagram != null) 'diagram': diagram!.toJson()};
}

class ReelScene with _JsonEquality {
  const ReelScene({required this.caption, required this.narration, this.diagram});
  final String caption;
  final String narration;
  final Diagram? diagram;
  factory ReelScene.fromJson(Map j) =>
      ReelScene(caption: _str(j, 'caption'), narration: _str(j, 'narration', or: _str(j, 'caption')), diagram: _diagram(j['diagram']));
  @override
  Map<String, Object?> toJson() => {'caption': caption, 'narration': narration, if (diagram != null) 'diagram': diagram!.toJson()};
}

class Quiz with _JsonEquality {
  const Quiz({required this.question, required this.options, required this.answer, required this.explanation});
  final String question;
  final List<String> options;
  final int answer;
  final String explanation;

  factory Quiz.fromJson(Map j) {
    final options = j['options'];
    if (options is! List || options.length < 2 || options.any((o) => o is! String)) {
      throw FeedPackError('a quiz needs at least 2 text options');
    }
    final answer = j['answer'];
    if (answer is! int || answer < 0 || answer >= options.length) throw FeedPackError('quiz answer out of range');
    return Quiz(question: _str(j, 'question'), options: options.cast<String>(), answer: answer, explanation: _str(j, 'explanation', or: ''));
  }

  @override
  Map<String, Object?> toJson() => {'question': question, 'options': options, 'answer': answer, 'explanation': explanation};
}

/// A web page a history post's answer used (design §5.4: 🌐 web, with links).
class WebSource with _JsonEquality {
  const WebSource({required this.title, required this.url});
  final String title;
  final String url;
  factory WebSource.fromJson(Map j) => WebSource(title: _str(j, 'title', or: _str(j, 'url')), url: _str(j, 'url'));
  @override
  Map<String, Object?> toJson() => {'title': title, 'url': url};
}

/// 🌐 "Newer sources say …": the book's version stays; this note adds what changed since.
class NewerNote with _JsonEquality {
  const NewerNote({required this.text, this.url});
  final String text;
  final String? url;
  factory NewerNote.fromJson(Map j) => NewerNote(text: _str(j, 'text'), url: j['url'] is String ? j['url'] as String : null);
  @override
  Map<String, Object?> toJson() => {'text': text, if (url != null) 'url': url};
}

BookPicture _picture(Map j) {
  final unit = j['unit'];
  if (unit is! int) throw FeedPackError('picture unit must be a number');
  return BookPicture(unit: unit, type: _enum(PictureType.values, j['type'], 'picture type'), number: _str(j, 'number'));
}

class Post with _JsonEquality {
  const Post({
    required this.id,
    required this.conceptId,
    required this.bookId,
    required this.kind,
    required this.language,
    required this.source,
    required this.citations,
    required this.title,
    required this.body,
    this.slides = const [],
    this.diagram,
    this.scenes = const [],
    this.quiz,
    this.adds = false,
    this.angle,
    this.links = const [],
    this.newer,
    this.picture,
    required this.createdAt,
  });

  final String id;
  final String conceptId;
  final String bookId;
  final PostKind kind;
  final String language;
  final SourceLabel source;
  final List<Citation> citations;
  final String title;

  /// Markdown with fenced code blocks (text and history posts; an intro line for the others).
  final String body;
  final List<Slide> slides;

  /// Text posts: one drawing under the text.
  final Diagram? diagram;
  final List<ReelScene> scenes;
  final Quiz? quiz;

  /// "You've seen this; here's what this book adds."
  final bool adds;

  /// Follow-up posts: the angle this one takes on its concept ('example', 'pitfall', …); null for a lesson.
  final String? angle;

  /// History posts: the web pages behind the answer (empty → 💭 general knowledge).
  final List<WebSource> links;
  final NewerNote? newer;

  /// Figure posts: which picture of the book this is.
  final BookPicture? picture;
  final DateTime createdAt;

  factory Post.fromJson(Map j) {
    final kind = _enum(PostKind.values, j['kind'], 'post kind');
    final citations = [
      for (final c in _list(j['citations'], 'citations'))
        if (c['unit'] is int) Citation(bookId: _str(c, 'bookId', or: _str(j, 'bookId')), unit: c['unit'] as int, quote: _str(c, 'quote'))
        else throw FeedPackError('citation unit must be a number')
    ];
    final slides = [for (final s in _list(j['slides'], 'slides')) Slide.fromJson(s)];
    final scenes = [for (final s in _list(j['scenes'], 'scenes')) ReelScene.fromJson(s)];
    final quiz = j['quiz'] is Map ? Quiz.fromJson(j['quiz'] as Map) : null;
    if (kind == PostKind.carousel && slides.length < 2) throw FeedPackError('a carousel needs at least 2 slides');
    if (kind == PostKind.reel && scenes.isEmpty) throw FeedPackError('a reel needs scenes');
    if (kind == PostKind.quiz && quiz == null) throw FeedPackError('a quick check needs its quiz');
    if (kind == PostKind.figure && j['picture'] is! Map) throw FeedPackError('a figure post needs its picture');
    final created = DateTime.tryParse(_str(j, 'createdAt'));
    if (created == null) throw FeedPackError('createdAt is not a date');
    return Post(
      id: _str(j, 'id'),
      conceptId: _str(j, 'conceptId'),
      bookId: _str(j, 'bookId'),
      kind: kind,
      language: _str(j, 'language', or: 'en'),
      source: _enum(SourceLabel.values, j['source'] ?? 'book', 'source'),
      citations: citations,
      title: _str(j, 'title', or: ''),
      body: _str(j, 'body', or: ''),
      slides: slides,
      diagram: postDiagram(j['diagram']),
      scenes: scenes,
      quiz: quiz,
      adds: j['adds'] == true,
      angle: j['angle'] is String ? j['angle'] as String : null,
      links: [for (final l in _list(j['links'], 'links')) WebSource.fromJson(l)],
      newer: j['newer'] is Map ? NewerNote.fromJson(j['newer'] as Map) : null,
      picture: j['picture'] is Map ? _picture(j['picture'] as Map) : null,
      createdAt: created.toUtc(),
    );
  }

  @override
  Map<String, Object?> toJson() => {
        'id': id,
        'conceptId': conceptId,
        'bookId': bookId,
        'kind': kind.name,
        'language': language,
        'source': source.name,
        'citations': [for (final c in citations) c.toJson()],
        'title': title,
        'body': body,
        if (slides.isNotEmpty) 'slides': [for (final s in slides) s.toJson()],
        if (diagram != null) 'diagram': diagram!.toJson(),
        if (scenes.isNotEmpty) 'scenes': [for (final s in scenes) s.toJson()],
        if (quiz != null) 'quiz': quiz!.toJson(),
        if (adds) 'adds': true,
        if (angle != null) 'angle': angle,
        if (links.isNotEmpty) 'links': [for (final l in links) l.toJson()],
        if (newer != null) 'newer': newer!.toJson(),
        if (picture case final p?) 'picture': {'unit': p.unit, 'type': p.type.name, 'number': p.number},
        'createdAt': createdAt.toUtc().toIso8601String(),
      };

  @override
  String toString() => 'Post($id)';
}
