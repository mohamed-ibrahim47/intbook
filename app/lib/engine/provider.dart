/// One interface for every AI service (design §5.1): Gemini free, Claude API key, and later the
/// Claude Code mode's feed packs. Every answer is JSON matching the request's schema.
library;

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

/// A web page a grounded answer used.
class WebSource {
  const WebSource({required this.title, required this.url});
  final String title;
  final String url;
}

class AiResponse {
  const AiResponse({
    required this.json,
    required this.model,
    required this.inputTokens,
    required this.outputTokens,
    this.sources = const [],
  });

  final String json;
  final String model;
  final int inputTokens;
  final int outputTokens;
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
  ProviderError(this.message, {this.status, this.transient = false});
  final int? status;
  final String message;

  /// Network trouble, timeouts, overload: worth trying again later. False means the answer itself
  /// was refused or unusable, which the map pass counts towards skipping a chapter.
  final bool transient;
  @override
  String toString() => 'ProviderError(${status ?? '-'}): $message';
}
