import 'dart:convert';

import '../core/concept_map.dart';
import '../core/post.dart';
import '../data/repository.dart';
import 'json_call.dart';
import 'language.dart';
import 'prompts.dart';
import 'provider.dart';

const historyTask = 'write_history';

/// Characters of book text sent per concept as "what the book says".
const historyExcerptChars = 1200;

/// Writes history cards (design §5.4): where an idea came from and why, from a web-grounded answer
/// when the provider can search (🌐 with links), otherwise from the model's own knowledge (💭).
/// Each card is given what the book says, so it must not contradict it. Saved as ready.
class HistoryWriter {
  HistoryWriter({required this.provider, required this.prompts, required this.repo, DateTime Function()? now})
      : _now = now ?? DateTime.now;

  final AiProvider provider;
  final Prompts prompts;
  final Repository repo;
  final DateTime Function() _now;

  Future<List<Post>> write(List<Concept> concepts) async {
    if (concepts.isEmpty) return const [];
    final language = await postLanguage(repo);
    final request = await _request(concepts, language);
    final wanted = {for (final c in concepts) c.id: c};

    AiResponse? res;
    Map<String, Map>? items;
    for (var attempt = 0; attempt < 2 && items == null; attempt++) {
      res = await provider.complete(request);
      try {
        items = _parse(extractJson(res.json));
      } on FormatException {
        items = null;
      }
    }
    if (items == null) throw ProviderError('$historyTask answer was not valid');

    final answer = res!;
    final asked = items.keys.where(wanted.containsKey).length;
    final base = _now().toUtc();
    final posts = <Post>[];
    for (final e in items.entries) {
      final c = wanted[e.key];
      final item = e.value;
      if (c == null || item['body'] is! String || (item['body'] as String).trim().isEmpty) continue;
      final at = base.add(Duration(microseconds: posts.length));
      final links = asked == 1 ? answer.sources : _linksFor('${item['title'] ?? ''} ${item['body']}', answer.spans);
      posts.add(Post(
        id: '${c.id}#history#${at.microsecondsSinceEpoch}',
        conceptId: c.id,
        bookId: c.bookId,
        kind: PostKind.history,
        language: language,
        source: links.isEmpty ? SourceLabel.general : SourceLabel.web,
        citations: const [],
        title: item['title'] is String ? item['title'] as String : c.name,
        body: item['body'] as String,
        links: links,
        // "Newer sources say" needs sources: without a web lookup there is nothing newer to report.
        newer: links.isEmpty ? null : _newer(item['newer']),
        createdAt: at,
      ));
    }
    await repo.savePosts(posts);
    return posts;
  }

  /// Sources whose supported text is part of this card (several cards share one grounded answer, so
  /// the answer's sources are not all about every card — M7 review I-1).
  static List<WebSource> _linksFor(String card, List<GroundedSpan> spans) {
    String norm(String s) => s.replaceAll(RegExp(r'\\[nrt]'), ' ').replaceAll(RegExp(r'[\\"*_`]'), '').replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
    final text = norm(card);
    bool inCard(String span) {
      final words = norm(span).split(' ').where((w) => w.isNotEmpty).toList();
      if (words.isEmpty) return false;
      if (words.length <= 6) return text.contains(words.join(' '));
      for (var i = 0; i + 6 <= words.length; i++) {
        if (text.contains(words.sublist(i, i + 6).join(' '))) return true;
      }
      return false;
    }

    final out = <String, WebSource>{};
    for (final s in spans) {
      if (!inCard(s.text)) continue;
      for (final w in s.sources) {
        if (out.length < 5) out.putIfAbsent(w.url, () => w);
      }
    }
    return out.values.toList();
  }

  NewerNote? _newer(Object? raw) {
    if (raw is! Map || raw['text'] is! String || (raw['text'] as String).trim().isEmpty) return null;
    final url = raw['url'];
    final web = url is String && (Uri.tryParse(url)?.isScheme('https') == true || Uri.tryParse(url)?.isScheme('http') == true);
    return NewerNote(text: (raw['text'] as String).trim(), url: web ? url : null);
  }

  Future<AiRequest> _request(List<Concept> concepts, String language) async {
    final b = StringBuffer(languageLine(language))..write('CONCEPTS\n');
    for (final c in concepts) {
      b.writeln('- ${c.id} | ${c.name} | ${c.summary} | book: ${await repo.bookTitle(c.bookId)}');
    }
    b.writeln('\nWHAT THE BOOK SAYS');
    for (final c in concepts) {
      final text = StringBuffer();
      for (final i in c.units) {
        if (text.length >= historyExcerptChars) break;
        final u = await repo.unit(c.bookId, i);
        if (u != null) text.write('${u.text} ');
      }
      final t = text.toString().trim();
      b.writeln('[${c.id}] ${t.length > historyExcerptChars ? '${t.substring(0, historyExcerptChars)}…' : t}');
    }
    return AiRequest(
      task: historyTask,
      system: prompts.system(historyTask),
      user: b.toString(),
      schema: prompts.schema(historyTask),
      tier: ModelTier.writer,
      webSearch: true,
    );
  }
}

Map<String, Map> _parse(String json) {
  final Object? root;
  try {
    root = jsonDecode(json);
  } on FormatException {
    throw const FormatException('not JSON');
  }
  final items = root is Map ? root['items'] : null;
  if (items is! List) throw const FormatException('missing items list');
  return {
    for (final i in items)
      if (i is Map && i['concept'] is String) i['concept'] as String: i,
  };
}
