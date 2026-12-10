import 'dart:convert';

import '../core/concept_map.dart';
import '../data/repository.dart';
import 'json_call.dart';
import 'prompts.dart';
import 'provider.dart';

const matchTask = 'match_books';

/// Cross-book matching (design §5.3.4): once a book's map is done, one cheap request links its
/// concepts to the same ideas in the other books.
class BookMatcher {
  BookMatcher({required this.provider, required this.prompts, required this.repo});

  final AiProvider provider;
  final Prompts prompts;
  final Repository repo;

  /// Returns how many links were stored. Records `matched:<bookId>` so it runs once per book.
  Future<int> match(String bookId) async {
    final map = await repo.loadMap();
    final own = map.concepts.values.where((c) => c.bookId == bookId).toList();
    final others = map.concepts.values.where((c) => c.bookId != bookId).toList();
    var stored = 0;
    if (own.isNotEmpty && others.isNotEmpty) {
      String lines(List<Concept> cs) => cs.map((c) => '- ${c.id} | ${c.name} | ${c.summary}').join('\n');
      final request = AiRequest(
        task: matchTask,
        system: prompts.system(matchTask),
        user: 'NEW BOOK\n${lines(own)}\n\nOTHER BOOKS\n${lines(others)}\n',
        schema: prompts.schema(matchTask),
        tier: ModelTier.cheap,
      );
      final pairs = await completeParsed(provider, request, _parse);
      for (final (a, b) in pairs) {
        final ca = map.concepts[a], cb = map.concepts[b];
        if (ca == null || cb == null || ca.bookId == cb.bookId) continue;
        if (ca.bookId != bookId && cb.bookId != bookId) continue;
        await repo.linkConcepts(a, b);
        stored++;
      }
    }
    await repo.setSetting('matched:$bookId', DateTime.now().toUtc().toIso8601String());
    return stored;
  }
}

List<(String, String)> _parse(String json) {
  final Object? root;
  try {
    root = jsonDecode(json);
  } on FormatException {
    throw const FormatException('not JSON');
  }
  final links = root is Map ? root['links'] : null;
  if (links is! List) throw const FormatException('missing links list');
  return [
    for (final l in links)
      if (l is Map && l['a'] is String && l['b'] is String) (l['a'] as String, l['b'] as String),
  ];
}
