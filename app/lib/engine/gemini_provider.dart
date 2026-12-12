import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'provider.dart';
import 'quota.dart';

const geminiBase = 'https://generativelanguage.googleapis.com/v1beta';

/// Google Gemini with the user's own AI Studio key (free tier by default). The key travels only
/// in the `x-goog-api-key` header and is scrubbed from every error message.
class GeminiProvider implements AiProvider {
  GeminiProvider({
    required String apiKey,
    required this.models,
    required this.quota,
    http.Client? client,
    Duration Function(int attempt)? backoff,
    this.requestTimeout = const Duration(seconds: 90),
    this.maxRetryDelay = const Duration(seconds: 60),
  })  : _key = apiKey,
        _client = client ?? http.Client(),
        _backoff = backoff ?? ((a) => Duration(seconds: a == 1 ? 2 : 8));

  final String _key;
  final Map<ModelTier, String> models;
  final QuotaPlanner quota;
  final http.Client _client;
  final Duration Function(int attempt) _backoff;
  final Duration requestTimeout;
  final Duration maxRetryDelay;
  static const _maxRetries = 2;

  @override
  String get id => 'gemini';

  Map<String, String> get _headers => {'x-goog-api-key': _key, 'content-type': 'application/json'};

  String _scrub(String s) => s.replaceAll(_key, '<key>');

  @override
  Future<AiResponse> complete(AiRequest r) async {
    final purpose = r.task == 'map_chapter' ? Purpose.map : Purpose.posts;
    final preferred = models[r.tier]!;
    var model = preferred;
    if (!await quota.canSpend(model, purpose)) {
      final cheap = models[ModelTier.cheap]!;
      if (r.tier == ModelTier.writer && await quota.canSpend(cheap, purpose)) {
        model = cheap;
      } else {
        throw QuotaExhausted(preferred, quota.nextReset());
      }
    }

    var grounded = r.webSearch;
    String bodyFor(bool grounded) => jsonEncode({
      'systemInstruction': {
        'parts': [
          {'text': r.system}
        ]
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': r.user}
          ]
        }
      ],
      // Search grounding and a response schema can't be combined: grounded requests ask for JSON in
      // the prompt and the answer is cut out with extractJson.
      if (grounded) 'tools': [
        {'google_search': {}}
      ],
      'generationConfig': grounded ? <String, Object?>{} : {'responseMimeType': 'application/json', 'responseJsonSchema': r.schema},
    });
    final url = Uri.parse('$geminiBase/models/$model:generateContent');

    for (var attempt = 0;; attempt++) {
      final http.Response res;
      try {
        res = await _client.post(url, headers: _headers, body: bodyFor(grounded)).timeout(requestTimeout);
      } on TimeoutException {
        throw ProviderError('Gemini did not answer within ${requestTimeout.inSeconds}s', transient: true);
      } on Object catch (e) {
        throw ProviderError(_scrub('network error: $e'), transient: true);
      }
      if (res.statusCode == 200) return _parse(res.body, model);
      if (res.statusCode == 400 && grounded && _refusesTool(res)) {
        grounded = false; // once: the same request without search, tagged general knowledge
        continue;
      }
      if (res.statusCode == 429) {
        final info = _QuotaInfo.from(res.body);
        if (info.perDay && grounded) {
          // Search grounding has its own daily limit: a per-day 429 on a grounded call may be that one.
          // Answer without search instead of marking the writer model used up (M7 review I-5); if it was
          // the model's own limit, the ungrounded retry hits it again and marks it then.
          grounded = false;
          continue;
        }
        if (info.perDay) {
          await quota.markExhausted(model);
          throw QuotaExhausted(model, quota.nextReset());
        }
        if (attempt < _maxRetries) {
          await Future<void>.delayed(_capped(info.retryDelay ?? _backoff(attempt + 1)));
          continue;
        }
      } else if (res.statusCode >= 500 && attempt < _maxRetries) {
        await Future<void>.delayed(_capped(_backoff(attempt + 1)));
        continue;
      }
      final transient = res.statusCode == 429 || res.statusCode >= 500;
      throw ProviderError(_scrub(_errorMessage(res)), status: res.statusCode, transient: transient);
    }
  }

  bool _refusesTool(http.Response res) =>
      RegExp('tool|search|grounding', caseSensitive: false).hasMatch(_errorMessage(res));

  Duration _capped(Duration d) => d > maxRetryDelay ? maxRetryDelay : d;

  Future<AiResponse> _parse(String body, String model) async {
    final Map<String, Object?> j;
    try {
      j = (jsonDecode(body) as Map).cast<String, Object?>();
    } on FormatException {
      throw ProviderError('Gemini returned something that is not JSON');
    }
    final candidates = j['candidates'] as List?;
    final parts = (candidates?.firstOrNull as Map?)?['content'] is Map
        ? (((candidates!.first as Map)['content'] as Map)['parts'] as List?) ?? const []
        : const [];
    final text = parts.map((p) => (p as Map)['text']).whereType<String>().join();
    if (text.isEmpty) {
      final reason = (j['promptFeedback'] as Map?)?['blockReason'] ?? (candidates?.firstOrNull as Map?)?['finishReason'];
      throw ProviderError('Gemini gave no answer${reason == null ? '' : ' ($reason)'}');
    }
    final usage = (j['usageMetadata'] as Map?) ?? const {};
    final chunks = ((candidates?.firstOrNull as Map?)?['groundingMetadata'] as Map?)?['groundingChunks'] as List? ?? const [];
    final byIndex = <WebSource?>[
      for (final c in chunks)
        switch ((c as Map?)?['web']) {
          {'uri': final String uri} when uri.isNotEmpty => WebSource(title: ((c!['web'] as Map)['title'] as String?) ?? uri, url: uri),
          _ => null,
        }
    ];
    final sources = <String, WebSource>{};
    for (final s in byIndex.nonNulls) {
      if (sources.length < 5) sources.putIfAbsent(s.url, () => s);
    }
    final supports = ((candidates?.firstOrNull as Map?)?['groundingMetadata'] as Map?)?['groundingSupports'] as List? ?? const [];
    final spans = <GroundedSpan>[
      for (final s in supports)
        if (s is Map && (s['segment'] as Map?)?['text'] is String)
          GroundedSpan(
            text: (s['segment'] as Map)['text'] as String,
            sources: [
              for (final i in (s['groundingChunkIndices'] as List? ?? const []))
                if (i is int && i >= 0 && i < byIndex.length && byIndex[i] != null) byIndex[i]!
            ],
          )
    ];
    final out = AiResponse(
      json: text,
      model: model,
      inputTokens: (usage['promptTokenCount'] as int?) ?? 0,
      outputTokens: ((usage['candidatesTokenCount'] as int?) ?? 0) + ((usage['thoughtsTokenCount'] as int?) ?? 0),
      sources: sources.values.toList(),
      spans: spans,
    );
    await quota.record(out);
    return out;
  }

  String _errorMessage(http.Response res) {
    try {
      final m = ((jsonDecode(res.body) as Map)['error'] as Map?)?['message'];
      if (m is String && m.isNotEmpty) return 'Gemini error ${res.statusCode}: $m';
    } on Object {
      // fall through
    }
    return 'Gemini error ${res.statusCode}';
  }

  @override
  Future<bool> validateKey() async {
    final http.Response res;
    try {
      res = await _client.get(Uri.parse('$geminiBase/models?pageSize=1'), headers: _headers).timeout(requestTimeout);
    } on Object catch (e) {
      throw ProviderError(_scrub('network error: $e'), transient: true);
    }
    if (res.statusCode == 200) return true;
    if (res.statusCode == 400 || res.statusCode == 401 || res.statusCode == 403) return false;
    throw ProviderError(_scrub(_errorMessage(res)), status: res.statusCode);
  }
}

class _QuotaInfo {
  _QuotaInfo(this.perDay, this.retryDelay);

  final bool perDay;
  final Duration? retryDelay;

  /// Reads Google's QuotaFailure / RetryInfo details from a 429 body.
  factory _QuotaInfo.from(String body) {
    var perDay = false;
    Duration? delay;
    try {
      final details = (((jsonDecode(body) as Map)['error'] as Map?)?['details'] as List?) ?? const [];
      for (final d in details.whereType<Map>()) {
        for (final v in (d['violations'] as List?)?.whereType<Map>() ?? const <Map>[]) {
          if ('${v['quotaId']}'.contains('PerDay')) perDay = true;
        }
        final rd = d['retryDelay'];
        if (rd is String) {
          final secs = double.tryParse(rd.replaceAll('s', ''));
          if (secs != null) delay = Duration(milliseconds: (secs * 1000).round());
        }
      }
    } on Object {
      // not JSON: treat as per-minute
    }
    return _QuotaInfo(perDay, delay);
  }
}
