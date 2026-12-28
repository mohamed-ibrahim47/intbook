import 'package:flutter/material.dart';

import '../app/app_state.dart';
import '../core/post.dart';
import 'theme.dart';

/// Card and avatar colours: dark enough for white text in both themes (contrast ≥ 4.5).
const cardTeal = Color(0xFF0B4F47), cardIndigo = Color(0xFF2F327C), cardAmber = Color(0xFF6A3B04);
const cardPlum = Color(0xFF5B2350), cardBlue = Color(0xFF17456E), cardGreen = Color(0xFF2C5320);
const cardColours = [cardTeal, cardIndigo, cardAmber, cardPlum, cardBlue, cardGreen];

/// How a post is drawn in the feed.
enum PostLook {
  /// Title and a few lines, then a diagram or the code.
  text,

  /// The title in large type on a coloured card, a few lines under it.
  statement,

  /// Slides on a coloured card.
  slides,

  /// A question; the answer opens on a tap.
  question,
}

/// The same number for the same text on every run (String.hashCode promises no such thing).
int stableHash(String s) => s.codeUnits.fold(7, (h, c) => (h * 31 + c) & 0x3fffffff);

const _statementAngles = {'pitfall', 'why', 'scenario'};

/// Longest title shown in large type.
const maxStatement = 90;

/// [figure]: a figure from the book stands under the text, so a plain lesson needs no large type.
PostLook lookOf(Post p, {bool figure = false}) {
  if (p.kind == PostKind.carousel) return PostLook.slides;
  if (p.kind != PostKind.text) return PostLook.text;
  if (p.angle == 'recall' && splitQuestion(p.body) != null) return PostLook.question;
  if (p.title.length > maxStatement || p.diagram != null) return PostLook.text;
  if (_statementAngles.contains(p.angle)) return PostLook.statement;
  // Every third lesson, so a run of new ideas doesn't look like a list.
  final plain = p.angle == null && !p.adds && !p.body.contains('```');
  return plain && !figure && stableHash(p.id) % 3 == 0 ? PostLook.statement : PostLook.text;
}

/// The colour of a post's card: amber warns, the others only tell posts apart.
Color cardColour(Post p) => switch (p.angle) {
      'pitfall' => cardAmber,
      'why' => cardPlum,
      'scenario' => cardBlue,
      _ => const [cardTeal, cardBlue, cardPlum, cardGreen][stableHash(p.conceptId) % 4],
    };

/// A book's colour: its place in the library, so neighbours differ.
Color bookColour(AppState state, String bookId) {
  final i = state.books.indexWhere((b) => b.id == bookId);
  return cardColours[(i < 0 ? 0 : i) % cardColours.length];
}

const _small = {'the', 'a', 'an', 'of', 'and', 'to', 'in', 'for', 'on', 'with'};

/// "Designing Data-Intensive Applications" → DD, "Kafka: The Definitive Guide" → Ka.
String bookInitials(String title) {
  final name = title.split(':').first;
  final words = [
    for (final w in name.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)))
      if (w.isNotEmpty && !_small.contains(w.toLowerCase())) w
  ];
  if (words.isEmpty) return 'B';
  String first(String w, int n) => String.fromCharCodes(w.runes.take(n));
  if (words.length == 1) return first(words[0], 1).toUpperCase() + first(words[0], 2).substring(first(words[0], 1).length).toLowerCase();
  return (first(words[0], 1) + first(words[1], 1)).toUpperCase();
}

/// A "Think first" post cut after its question, or null when it doesn't open with one.
({String question, String answer})? splitQuestion(String body) {
  final text = body.trim().replaceAll('\r\n', '\n');
  final cut = text.indexOf(RegExp(r'\n\s*\n'));
  if (cut < 0) return null;
  final question = text.substring(0, cut).trim(), answer = text.substring(cut).trim();
  if (answer.isEmpty || question.startsWith('```') || !question.contains(RegExp('[?؟]'))) return null;
  return (question: question, answer: answer);
}

/// Diagrams and text on a coloured card, whatever the app's theme is.
ThemeData onCardTheme(BuildContext context) {
  final base = intbookTheme(Brightness.dark);
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(
      onSurface: Colors.white,
      onSurfaceVariant: Colors.white.withValues(alpha: 0.86),
      surfaceContainer: Colors.white.withValues(alpha: 0.08),
      surfaceContainerHighest: Colors.black.withValues(alpha: 0.28),
      outlineVariant: Colors.white.withValues(alpha: 0.42),
    ),
    textTheme: Theme.of(context).textTheme.apply(bodyColor: Colors.white, displayColor: Colors.white),
  );
}
