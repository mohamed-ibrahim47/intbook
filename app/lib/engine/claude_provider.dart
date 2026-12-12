import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/repository.dart';
import 'provider.dart';

const claudeBase = 'https://api.anthropic.com/v1';

/// The reader's own Claude Console key, over the Messages API (design §5.2). Dart has no official
/// Anthropic SDK, so this is raw HTTP. The picked model writes everything; the map pass uses lower
/// effort. Adaptive thinking is on by default for these models, so no `thinking` field is sent.
class ClaudeProvider implements AiProvider {
  ClaudeProvider({
    required String apiKey,
    required this.model,
    required this.repo,
    http.Client? client,
    this.webSearch = false,
    Duration Function(int attempt)? backoff,
    DateTime Function()? now,
    this.requestTimeout = const Duration(minutes: 10), // as the Anthropic SDKs: long answers take minutes
    this.maxRetryDelay = const Duration(seconds: 60),
  })  : _key = apiKey,
        _client = client ?? http.Client(),
        _backoff = backoff ?? ((a) => Duration(seconds: a == 1 ? 2 : 8)),
        _now = now ?? DateTime.now;

  final String _key;
  final String model;
  final Repository repo;

  /// History cards may search the web (billed extra by Anthropic; the reader opts in).
  final bool webSearch;
  final http.Client _client;
  final Duration Function(int attempt) _backoff;
  final DateTime Function() _now;
  final Duration requestTimeout;
  final Duration maxRetryDelay;
  static const _maxRetries = 2;

  @override
  String get id => 'claude';

  /// Sonnet and Opus fall back server-side when a safety classifier declines; Haiku has no fallback.
  bool get _fallbacks => model != 'claude-haiku-5-5';

  Map<String, String> get _headers => {
        'x-api-key': _key,
        'anthropic-version': '2023-06-01',
        'content-type': 'application/json',
        if (_fallbacks) 'anthropic-beta': 'server-side-fallback-2026-07-01',
      };

  String _scrub(String s) => s.replaceAll(_key, '<key>');

  /// Usage is kept per calendar month (UTC) for the "spent" line.
  String get _month {
    final n = _now().toUtc();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}';
  }

  @override
  Future<AiResponse> complete(AiRequest r) async {
    final body = jsonEncode({
      'model': model,
      'max_tokens': 16000,
      // The schema goes in the prompt: the answer is cut out with extractJson like Gemini's grounded answers.
      'system': '${r.system}\n\nThe JSON answer must match this JSON schema:\n${jsonEncode(r.schema)}',
      'messages': [
        {'role': 'user', 'content': r.user}
      ],
      'output_config': {'effort': r.tier == ModelTier.cheap ? 'low' : 'medium'},
      if (_fallbacks) 'fallbacks': 'default',
      if (r.webSearch && webSearch) 'tools': [
        {'type': 'web_search_20260318', 'name': 'web_search', 'max_uses': 3}
      ],
    });
    for (var attempt = 0;; attempt++) {
      final http.Response res;
      try {
        res = await _client.post(Uri.parse('$claudeBase/messages'), headers: _headers, body: body).timeout(requestTimeout);
      } on TimeoutException {
        // Anthropic keeps writing (and billing) an answer the app stopped waiting for: never send it again.
        throw ProviderError('Claude did not answer within ${requestTimeout.inMinutes} minutes', transient: true);
      } on Object catch (e) {
        if (attempt < _maxRetries) {
          await Future<void>.delayed(_backoff(attempt + 1));
          continue;
        }
        throw ProviderError(_scrub('network error: $e'), transient: true);
      }
      if (res.statusCode == 200) return _parse(res.body);
      final transient = res.statusCode == 429 || res.statusCode == 529 || res.statusCode >= 500;
      if (transient && attempt < _maxRetries) {
        final after = int.tryParse(res.headers['retry-after'] ?? '');
        final wait = after == null ? _backoff(attempt + 1) : Duration(seconds: after);
        await Future<void>.delayed(wait > maxRetryDelay ? maxRetryDelay : wait);
        continue;
      }
      final message = _scrub(_errorMessage(res));
      throw ProviderError(message, status: res.statusCode, transient: transient, billing: message == _lowBalance);
    }
  }

  static const _lowBalance = 'Your Anthropic credit balance is too low. Add credit in the Claude Console.';

  String _errorMessage(http.Response res) {
    String message;
    try {
      message = (((jsonDecode(res.body) as Map)['error'] as Map?)?['message'] as String?) ?? 'HTTP ${res.statusCode}';
    } on Object {
      message = 'HTTP ${res.statusCode}';
    }
    if (message.toLowerCase().contains('credit balance')) return _lowBalance;
    if (res.statusCode == 529) return 'Claude is overloaded right now';
    return message;
  }

  Future<AiResponse> _parse(String raw) async {
    final Map<String, Object?> j;
    try {
      j = (jsonDecode(raw) as Map).cast<String, Object?>();
    } on FormatException {
      throw ProviderError('Claude returned something that is not JSON');
    }
    // Every answer is billed, failed ones too: count it before anything can throw.
    final usage = (j['usage'] as Map?) ?? const {};
    final usedModel = (j['model'] as String?) ?? model;
    final inputTokens = (usage['input_tokens'] as int?) ?? 0, outputTokens = (usage['output_tokens'] as int?) ?? 0;
    await repo.addUsage('claude', usedModel, _month, inputTokens: inputTokens, outputTokens: outputTokens);
    // Always check why it stopped before reading the content.
    switch (j['stop_reason']) {
      case 'refusal':
        throw ProviderError('Claude declined this request.');
      case 'max_tokens':
        throw ProviderError('Claude ran out of room for the answer');
    }
    final content = (j['content'] as List?) ?? const [];
    final text = StringBuffer();
    final sources = <String, WebSource>{};
    final spans = <GroundedSpan>[];
    for (final b in content.whereType<Map>()) {
      switch (b['type']) {
        case 'text':
          final t = (b['text'] as String?) ?? '';
          text.write(t);
          final cited = [
            for (final c in (b['citations'] as List? ?? const []).whereType<Map>())
              if (c['type'] == 'web_search_result_location' && c['url'] is String)
                WebSource(title: (c['title'] as String?) ?? c['url'] as String, url: c['url'] as String)
          ];
          if (cited.isNotEmpty) spans.add(GroundedSpan(text: t, sources: cited));
        case 'web_search_tool_result':
          final results = b['content'];
          if (results is List) {
            for (final s in results.whereType<Map>()) {
              final url = s['url'];
              if (s['type'] == 'web_search_result' && url is String && sources.length < 5) {
                sources.putIfAbsent(url, () => WebSource(title: (s['title'] as String?) ?? url, url: url));
              }
            }
          }
      }
    }
    if (text.isEmpty) throw ProviderError('Claude gave no answer');
    return AiResponse(
      json: text.toString(),
      model: usedModel,
      inputTokens: inputTokens,
      outputTokens: outputTokens,
      sources: sources.values.toList(),
      spans: spans,
    );
  }

  /// A free call (lists models): true when the key is accepted.
  @override
  Future<bool> validateKey() async {
    final http.Response res;
    try {
      res = await _client.get(Uri.parse('$claudeBase/models'), headers: _headers).timeout(requestTimeout);
    } on Object catch (e) {
      throw ProviderError(_scrub('network error: $e'), transient: true);
    }
    if (res.statusCode == 200) return true;
    if (res.statusCode == 401 || res.statusCode == 403) return false;
    throw ProviderError(_scrub(_errorMessage(res)), status: res.statusCode);
  }
}
