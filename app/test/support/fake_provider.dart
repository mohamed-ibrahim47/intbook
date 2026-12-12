import 'package:intbook/engine/provider.dart';

/// Scripted AI: returns the answers for each task in order and records every request.
class FakeProvider implements AiProvider {
  FakeProvider(Map<String, List<String>> answersByTask, {this.quotaOnCall, DateTime? quotaResetsAt, this.webSources = const [], this.webSpans = const []})
      : _answers = {for (final e in answersByTask.entries) e.key: List.of(e.value)},
        quotaResetsAt = quotaResetsAt ?? DateTime.utc(2026, 12, 11, 8);

  final Map<String, List<String>> _answers;

  /// 1-based call number that throws [QuotaExhausted] instead of answering.
  final int? quotaOnCall;
  final DateTime quotaResetsAt;
  final requests = <AiRequest>[];

  /// Returned as [AiResponse.sources] for web-search requests.
  final List<WebSource> webSources;
  final List<GroundedSpan> webSpans;

  @override
  String get id => 'fake';

  @override
  Future<AiResponse> complete(AiRequest r) async {
    requests.add(r);
    if (quotaOnCall != null && requests.length == quotaOnCall) {
      throw QuotaExhausted('fake-${r.tier.name}', quotaResetsAt);
    }
    final queue = _answers[r.task];
    if (queue == null || queue.isEmpty) throw StateError('FakeProvider has no answer left for ${r.task}');
    final json = queue.removeAt(0);
    return AiResponse(
        json: json,
        model: 'fake-${r.tier.name}',
        inputTokens: r.user.length ~/ 4,
        outputTokens: json.length ~/ 4,
        sources: r.webSearch ? webSources : const [],
        spans: r.webSearch ? webSpans : const []);
  }

  @override
  Future<bool> validateKey() async => true;
}
