/// One interface for every AI service (design §5.1): Gemini free, Claude API key, and later the
/// Claude Code mode's feed packs. Every answer is JSON matching the request's schema.
library;

import '../core/post.dart' show WebSource;

export '../core/post.dart' show WebSource;

enum ModelTier { cheap, writer }

class AiRequest {
  const AiRequest({
    required this.task,
    required this.system,
    required this.user,
    required this.schema,
    required this.tier,
    this.webSearch = false,
  });

  /// Prompt name in engine/prompts, e.g. 'map_chapter'.
  final String task;
  final String system;
  final String user;
  final Map<String, Object?> schema;
  final ModelTier tier;

  /// Ground the answer in a web search (history posts). The provider may fall back to an
  /// ungrounded answer; then [AiResponse.sources] is empty.
  final bool webSearch;
}



class AiResponse {
  const AiResponse({
    required this.json,
    required this.model,
    required this.inputTokens,
    required this.outputTokens,
    this.sources = const [],
    this.spans = const [],
  });

  final String json;
  final String model;
  final int inputTokens;
  final int outputTokens;
  final List<WebSource> sources;

  /// Which parts of the answer text each source supports (grounded answers).
  final List<GroundedSpan> spans;
}

/// A piece of a grounded answer and the web pages behind it.
class GroundedSpan {
  const GroundedSpan({required this.text, required this.sources});
  final String text;
  final List<WebSource> sources;
}

abstract class AiProvider {
  String get id;
  Future<AiResponse> complete(AiRequest r);

  /// A zero-token check that the key works.
  Future<bool> validateKey();
}

/// The model's daily quota is used up; try again after [resetsAt].
class QuotaExhausted implements Exception {
  QuotaExhausted(this.model, this.resetsAt);
  final String model;
  final DateTime resetsAt;
  @override
  String toString() => 'QuotaExhausted($model until $resetsAt)';
}

class ProviderError implements Exception {
  ProviderError(this.message, {this.status, this.transient = false, this.billing = false});
  final int? status;
  final String message;

  /// The account has no credit left (Claude API): only the reader can fix that.
  final bool billing;

  /// The key is refused (401/403, Gemini's 400 "API key not valid") or the account can't pay: every
  /// request will fail the same way until the reader acts, so a fill stops at the first one and
  /// nothing counts towards giving up a chapter or concept.
  bool get account => billing || status == 401 || status == 403 || (status == 400 && message.toLowerCase().contains('api key'));

  /// Network trouble, timeouts, overload: worth trying again later. False means the answer itself
  /// was refused or unusable, which the map pass counts towards skipping a chapter.
  final bool transient;
  @override
  String toString() => 'ProviderError(${status ?? '-'}): $message';
}
