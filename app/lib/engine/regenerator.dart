import '../core/post.dart';
import '../data/repository.dart';
import 'more_writer.dart';
import 'post_writer.dart';
import 'prompts.dart';
import 'provider.dart';

class RegenResult {
  const RegenResult({required this.fixed, required this.message, this.post});
  final bool fixed;

  /// One line for the reader (a snackbar).
  final String message;

  /// The replacement, when [fixed].
  final Post? post;
}

const noteSavedMessage = 'Thanks. Your note is saved.';
const fixedMessage = 'Rewritten from the book.';
const notFixedMessage = "Couldn't fix this post. Your note is saved.";

/// "⚠ This is wrong" (design §5.4): rewrites a post from its pages with the reader's note and the
/// stricter prompt. The replacement takes the old post's place (same time in the feed order); the old
/// one stays in the database as `flagged` for debugging. A rewrite that fails the quote check twice
/// leaves the old post as it was. Never throws.
class Regenerator {
  Regenerator({required this.provider, required this.prompts, required this.repo, DateTime Function()? now})
      : _writer = PostWriter(provider: provider, prompts: prompts, repo: repo, now: now),
        _more = MoreWriter(provider: provider, prompts: prompts, repo: repo, now: now);

  final AiProvider provider;
  final Prompts prompts;
  final Repository repo;
  final PostWriter _writer;
  final MoreWriter _more;

  Future<RegenResult> regenerate(String postId, String note) async {
    try {
      final old = await repo.postById(postId);
      if (old == null || old.kind == PostKind.history || old.kind == PostKind.figure) return const RegenResult(fixed: false, message: noteSavedMessage);
      final map = await repo.loadMap();
      final concept = map.concepts[old.conceptId];
      if (concept == null) return const RegenResult(fixed: false, message: noteSavedMessage);
      // A "what this book adds" post is rewritten as one again, against the twin already learned.
      final twin = old.adds ? map.linkedTo(concept.id).map((id) => map.concepts[id]).nonNulls.firstOrNull : null;

      // A follow-up is rewritten as the same angle, not as a second first lesson.
      final angle = old.angle;
      final posts = angle != null
          ? await _more.write([MoreJob(concept: concept, angles: [angle], flagNote: note, flaggedText: _text(old))], save: false)
          : (await _writer.write([
        WriteJob(
          concept: concept,
          reel: old.kind == PostKind.reel,
          seenElsewhere: twin,
          flagNote: note,
          flaggedText: _text(old),
        )
      ], save: false)).posts;
      final made = posts.where((p) => _sameSlot(p.kind, old.kind)).firstOrNull;
      if (made == null) return const RegenResult(fixed: false, message: notFixedMessage);

      // Same time as the old post, so it sits where the old one was in feed order.
      final json = made.toJson()..['createdAt'] = old.createdAt.toUtc().toIso8601String();
      final replacement = Post.fromJson(json);
      await repo.replacePost(old.id, replacement);
      return RegenResult(fixed: true, message: fixedMessage, post: replacement);
    } on QuotaExhausted {
      return const RegenResult(fixed: false, message: "Today's free requests are used up. Your note is saved.");
    } on Object {
      return const RegenResult(fixed: false, message: "Couldn't rewrite it right now. Your note is saved.");
    }
  }

  static bool _sameSlot(PostKind made, PostKind old) => switch (old) {
        PostKind.text || PostKind.carousel => made == PostKind.text || made == PostKind.carousel,
        _ => made == old,
      };

  static String _text(Post p) => [
        p.title,
        p.body,
        for (final s in p.slides) s.caption,
        for (final s in p.scenes) s.narration,
        if (p.quiz != null) ...[p.quiz!.question, ...p.quiz!.options, p.quiz!.explanation],
      ].where((s) => s.trim().isNotEmpty).join(' / ');
}
