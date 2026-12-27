import 'dart:convert';

import '../core/concept_map.dart';
import '../core/post.dart';
import '../core/text_unit.dart';
import '../data/repository.dart';
import 'json_call.dart';
import 'post_writer.dart' show checkedCitations, unitBlocks;
import 'prompts.dart';
import 'provider.dart';

const askTask = 'ask_book';

/// Longest question sent, and how much book text goes with it (in characters): the idea's own pages first.
const maxQuestion = 400, maxAskChars = 40000, maxOwnChars = 24000;

/// The answer as a stored post, or one line saying why there is none.
class AskResult {
  const AskResult({this.answer, this.message = ''});
  final Post? answer;
  final String message;
}

const notInPages = "The pages I looked at don't answer that. Try other words, or ask from another idea.";
const _failed = "Couldn't get an answer right now. Check the connection and try again.";
const notBackedUp = "I couldn't find that answer's words in the book, so I'm not showing it. Try asking another way.";

/// Answers a reader's question from the book (one request to the cheap model). The rule of the posts holds here
/// too: nothing is shown as the book's unless a quote behind it is really on the page.
class Asker {
  Asker({required this.provider, required this.prompts, required this.repo, DateTime Function()? now}) : _now = now ?? DateTime.now;

  final AiProvider provider;
  final Prompts prompts;
  final Repository repo;
  final DateTime Function() _now;

  Future<AskResult> ask(Concept c, String question) async {
    final q = question.trim();
    if (q.isEmpty) return const AskResult(message: 'Type a question first.');
    final asked = q.length > maxQuestion ? q.substring(0, maxQuestion) : q;
    try {
      final sent = await _pages(c, asked);
      final user = StringBuffer('CONCEPT\n${c.name} | ${c.summary}\n\nQUESTION\n$asked\n\n')..write(unitBlocks({c.id: sent}));
      final a = await completeParsed(
          provider,
          AiRequest(task: askTask, system: prompts.system(askTask), user: user.toString(), schema: prompts.schema(askTask), tier: ModelTier.cheap),
          _parse);
      final text = a['answer'];
      if (a['found'] != true || text is! String || text.trim().isEmpty) return const AskResult(message: notInPages);
      final quotes = <Citation>[
        for (final raw in a['citations'] is List ? a['citations'] as List : const [])
          ...?await checkedCitations(repo, c, sent, [raw])
      ];
      if (quotes.isEmpty) return const AskResult(message: notBackedUp);
      final at = _now().toUtc();
      final post = Post(
        id: '${c.id}#answer#${at.microsecondsSinceEpoch}',
        conceptId: c.id,
        bookId: c.bookId,
        kind: PostKind.answer,
        language: _arabic.hasMatch(text) ? 'ar' : 'en',
        source: SourceLabel.book,
        citations: quotes,
        title: asked,
        body: text.trim(),
        createdAt: at,
      );
      await repo.savePosts([post], status: 'seen'); // in its thread, never in the feed's stock
      return AskResult(answer: post);
    } on QuotaExhausted catch (e) {
      final l = e.resetsAt.toLocal();
      return AskResult(
          message: "Today's free requests are used up. Ask again after ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}.");
    } on ProviderError catch (e) {
      if (e.billing) return const AskResult(message: 'Your AI account has no credit left.');
      if (e.account) return const AskResult(message: 'The AI service refused the key. Check it in Library › Settings.');
      return const AskResult(message: _failed);
    } on Object {
      return const AskResult(message: _failed);
    }
  }

  /// The idea's own pages, then the pages of the book that share the question's words, in book order.
  Future<List<TextUnit>> _pages(Concept c, String question) async {
    final out = <int, TextUnit>{};
    var room = maxOwnChars;
    void add(TextUnit u) {
      if (out.containsKey(u.index) || room < 500) return;
      final text = u.text.length > room ? u.text.substring(0, room) : u.text;
      out[u.index] = TextUnit(bookId: u.bookId, index: u.index, chapter: u.chapter, label: u.label, text: text);
      room -= text.length;
    }

    for (final i in c.units) {
      final u = await repo.unit(c.bookId, i);
      if (u != null) add(u);
    }
    room = maxAskChars - (maxOwnChars - room);
    for (final u in await repo.searchUnits(c.bookId, questionWords(question))) {
      add(u);
    }
    return out.values.toList()..sort((a, b) => a.index.compareTo(b.index));
  }

  static Map _parse(String json) {
    final Object? root;
    try {
      root = jsonDecode(json);
    } on FormatException {
      throw const FormatException('not JSON');
    }
    if (root is! Map) throw const FormatException('not an object');
    return root;
  }
}

final _arabic = RegExp(r'[\u0600-\u06FF]');
final _word = RegExp(r'[\p{L}\p{N}](?:[\p{L}\p{N}._-]*[\p{L}\p{N}])?', unicode: true);
const _common = {
  'the', 'and', 'for', 'with', 'that', 'this', 'from', 'have', 'has', 'will', 'can', 'should', 'would', 'could', 'which', 'who', 'are', 'was', //
  'were', 'not', 'but', 'you', 'your', 'its', 'into', 'than', 'then', 'there', 'their', 'about', 'what', 'when', 'where', 'why', 'how', 'does', 'did',
  'use', 'using', 'get', 'any', 'all', 'one', 'between', 'mean', 'happen', 'happens', 'explain',
};

final _plural = RegExp(r'^\p{L}{3,}[^s\P{L}]s$', unicode: true);

/// The words worth looking for in the book: no question words, no plural s (setting names stay whole).
Set<String> questionWords(String question) => {
      for (final m in _word.allMatches(question.toLowerCase()))
        if (m[0]!.length > 2 && !_common.contains(m[0]!)) _plural.hasMatch(m[0]!) ? m[0]!.substring(0, m[0]!.length - 1) : m[0]!
    }.take(12).toSet();
