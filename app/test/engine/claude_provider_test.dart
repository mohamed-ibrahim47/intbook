import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/claude_provider.dart';
import 'package:intbook/engine/feed_filler.dart' show isKeyRejection;
import 'package:intbook/engine/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const key = 'sk-ant-api03-SECRET';

http.Response json(Object body, [int status = 200, Map<String, String> headers = const {}]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json', ...headers});

Map<String, Object?> message(List<Map<String, Object?>> content, {String stop = 'end_turn', String model = 'claude-sonnet-5-5'}) => {
      'id': 'msg_1',
      'type': 'message',
      'role': 'assistant',
      'model': model,
      'content': content,
      'stop_reason': stop,
      'usage': {'input_tokens': 1200, 'output_tokens': 340},
    };

const req = AiRequest(task: 'write_posts', system: 'SYS', user: 'USER', schema: {'type': 'object'}, tier: ModelTier.writer);

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  setUp(() async => repo = Repository(await openIntbookDb(inMemoryDatabasePath)));
  tearDown(() => repo.db.close());

  ClaudeProvider provider(MockClient c, {String model = 'claude-sonnet-5-5', bool webSearch = false}) => ClaudeProvider(
      apiKey: key, model: model, repo: repo, client: c, webSearch: webSearch, backoff: (_) => Duration.zero, now: () => DateTime.utc(2026, 12, 12, 9));

  test('request: headers, model, system with the schema, effort per tier, no sampling or thinking fields', () async {
    final sent = <http.Request>[];
    final p = provider(MockClient((r) async {
      sent.add(r);
      return json(message([{'type': 'text', 'text': '{"items":[]}'}]));
    }));
    await p.complete(req);
    await p.complete(const AiRequest(task: 'map_chapter', system: 'S', user: 'U', schema: {}, tier: ModelTier.cheap));
    final r = sent.first;
    expect(r.url.toString(), 'https://api.anthropic.com/v1/messages');
    expect(r.headers['x-api-key'], key);
    expect(r.headers['anthropic-version'], '2023-06-01');
    expect(r.headers['anthropic-beta'], 'server-side-fallback-2026-07-01');
    final body = jsonDecode(r.body) as Map;
    expect(body['model'], 'claude-sonnet-5-5');
    expect(body['max_tokens'], 16000);
    expect(body['system'], startsWith('SYS'));
    expect(body['system'], contains('{"type":"object"}'));
    expect(body['messages'], [{'role': 'user', 'content': 'USER'}]);
    expect(body['output_config'], {'effort': 'medium'});
    expect(body['fallbacks'], 'default');
    for (final k in ['temperature', 'top_p', 'top_k', 'thinking', 'tools']) {
      expect(body.containsKey(k), isFalse, reason: k);
    }
    expect((jsonDecode(sent[1].body) as Map)['output_config'], {'effort': 'low'});
  });

  test('Haiku sends no fallbacks (no server-side fallback for it)', () async {
    late http.Request sent;
    await provider(model: 'claude-haiku-5-5', MockClient((r) async {
      sent = r;
      return json(message([{'type': 'text', 'text': '{}'}], model: 'claude-haiku-5-5'));
    })).complete(req);
    expect(sent.headers.containsKey('anthropic-beta'), isFalse);
    expect((jsonDecode(sent.body) as Map).containsKey('fallbacks'), isFalse);
  });

  test('only text blocks are joined; thinking is ignored; usage is recorded for the month', () async {
    final r = await provider(MockClient((_) async => json(message([
          {'type': 'thinking', 'thinking': '', 'signature': 'x'},
          {'type': 'text', 'text': 'Here it is:\n{"items":'},
          {'type': 'text', 'text': '[]}'},
        ])))).complete(req);
    expect(r.json, 'Here it is:\n{"items":[]}');
    expect((r.model, r.inputTokens, r.outputTokens), ('claude-sonnet-5-5', 1200, 340));
    expect(await repo.usage('claude', 'claude-sonnet-5-5', '2026-12'), (requests: 1, inputTokens: 1200, outputTokens: 340));
  });

  test('refusal and max_tokens stop reasons are errors', () async {
    await expectLater(provider(MockClient((_) async => json(message([], stop: 'refusal')))).complete(req),
        throwsA(isA<ProviderError>().having((e) => e.message, 'message', 'Claude declined this request.')));
    await expectLater(provider(MockClient((_) async => json(message([{'type': 'text', 'text': '{"a'}], stop: 'max_tokens')))).complete(req),
        throwsA(isA<ProviderError>().having((e) => e.transient, 'transient', isFalse)));
  });

  test('401 is a key rejection, with the key scrubbed; a low balance reads as billing', () async {
    try {
      await provider(MockClient((_) async => json({'type': 'error', 'error': {'type': 'authentication_error', 'message': 'invalid x-api-key $key'}}, 401))).complete(req);
      fail('should throw');
    } on ProviderError catch (e) {
      expect(isKeyRejection(e), isTrue);
      expect(e.toString(), isNot(contains(key)));
    }
    await expectLater(
        provider(MockClient((_) async => json({'type': 'error', 'error': {'type': 'invalid_request_error', 'message': 'Your credit balance is too low to access the Anthropic API.'}}, 400))).complete(req),
        throwsA(isA<ProviderError>().having((e) => e.message, 'message', 'Your Anthropic credit balance is too low. Add credit in the Claude Console.')));
  });

  test('429 and 529 are retried, then a transient error', () async {
    var calls = 0;
    final r = await provider(MockClient((_) async {
      calls++;
      return calls == 1
          ? json({'type': 'error', 'error': {'type': 'rate_limit_error', 'message': 'slow down'}}, 429, {'retry-after': '1'})
          : calls == 2
              ? json({'type': 'error', 'error': {'type': 'overloaded_error', 'message': 'Overloaded'}}, 529)
              : json(message([{'type': 'text', 'text': '{}'}]));
    })).complete(req);
    expect(r.json, '{}');
    expect(calls, 3);
    calls = 0;
    await expectLater(
        provider(MockClient((_) async {
          calls++;
          return json({'type': 'error', 'error': {'type': 'overloaded_error', 'message': 'Overloaded'}}, 529);
        })).complete(req),
        throwsA(isA<ProviderError>().having((e) => e.transient, 'transient', isTrue)));
    expect(calls, 3);
    await expectLater(provider(MockClient((_) async => throw const SocketException('down'))).complete(req),
        throwsA(isA<ProviderError>().having((e) => e.transient, 'transient', isTrue)));
  });

  group('web search for history', () {
    const history = AiRequest(task: 'write_history', system: 'S', user: 'U', schema: {}, tier: ModelTier.writer, webSearch: true);

    test('on: the tool is sent; sources and cited spans come back', () async {
      late Map body;
      final r = await provider(webSearch: true, MockClient((rq) async {
        body = jsonDecode(rq.body) as Map;
        return json(message([
          {'type': 'server_tool_use', 'id': 's1', 'name': 'web_search', 'input': {'query': 'kafka isr history'}},
          {
            'type': 'web_search_tool_result',
            'tool_use_id': 's1',
            'content': [
              {'type': 'web_search_result', 'url': 'https://kafka.apache.org/a', 'title': 'Kafka docs', 'encrypted_content': 'x'},
              {'type': 'web_search_result', 'url': 'https://example.com/b', 'title': 'Blog', 'encrypted_content': 'y'},
            ],
          },
          {
            'type': 'text',
            'text': 'ISR came with Kafka 0.8.',
            'citations': [
              {'type': 'web_search_result_location', 'url': 'https://kafka.apache.org/a', 'title': 'Kafka docs', 'cited_text': 'In 0.8 replication…', 'encrypted_index': 'z'}
            ],
          },
          {'type': 'text', 'text': ' {"items":[]}'},
        ]));
      })).complete(history);
      expect(body['tools'], [{'type': 'web_search_20260318', 'name': 'web_search', 'max_uses': 3}]);
      expect(r.sources.map((s) => s.url), ['https://kafka.apache.org/a', 'https://example.com/b']);
      expect(r.spans.single.text, 'ISR came with Kafka 0.8.');
      expect(r.spans.single.sources.single.url, 'https://kafka.apache.org/a');
      expect(r.json, 'ISR came with Kafka 0.8. {"items":[]}');
    });

    test('off: no tool, even for a history request', () async {
      late Map body;
      await provider(MockClient((rq) async {
        body = jsonDecode(rq.body) as Map;
        return json(message([{'type': 'text', 'text': '{}'}]));
      })).complete(history);
      expect(body.containsKey('tools'), isFalse);
    });
  });

  test('validateKey lists models (free): 200 valid, 401 not', () async {
    expect(await provider(MockClient((r) async {
      expect(r.url.toString(), 'https://api.anthropic.com/v1/models');
      expect(r.method, 'GET');
      return json({'data': []});
    })).validateKey(), isTrue);
    expect(await provider(MockClient((_) async => json({'type': 'error'}, 401))).validateKey(), isFalse);
  });

  group('M10 review fixes', () {
    test('C1: a low balance and a 401 are account errors (the fill stops on them)', () async {
      ProviderError? low, bad;
      try {
        await provider(MockClient((_) async => json({'type': 'error', 'error': {'type': 'invalid_request_error', 'message': 'Your credit balance is too low to access the Anthropic API.'}}, 400))).complete(req);
      } on ProviderError catch (e) {
        low = e;
      }
      try {
        await provider(MockClient((_) async => json({'type': 'error', 'error': {'type': 'authentication_error', 'message': 'invalid x-api-key'}}, 401))).complete(req);
      } on ProviderError catch (e) {
        bad = e;
      }
      expect(low!.billing, isTrue);
      expect(low.account, isTrue);
      expect(bad!.account, isTrue);
      expect(bad.billing, isFalse);
    });

    test('I1: a POST that timed out is not sent again (Anthropic still bills it); the default wait is 10 minutes', () async {
      var calls = 0;
      final p = ClaudeProvider(
          apiKey: key, model: 'claude-sonnet-5-5', repo: repo, backoff: (_) => Duration.zero, requestTimeout: const Duration(milliseconds: 20),
          client: MockClient((_) async {
            calls++;
            await Future<void>.delayed(const Duration(seconds: 1));
            return json(message([{'type': 'text', 'text': '{}'}]));
          }));
      await expectLater(p.complete(req), throwsA(isA<ProviderError>().having((e) => e.transient, 'transient', isTrue)));
      expect(calls, 1);
      expect(ClaudeProvider(apiKey: key, model: 'm', repo: repo).requestTimeout, const Duration(minutes: 10));
    });

    test('I1: a connection that fails before any answer is still retried', () async {
      var calls = 0;
      final p = provider(MockClient((_) async {
        if (++calls < 3) throw const SocketException('connection refused');
        return json(message([{'type': 'text', 'text': '{}'}]));
      }));
      await p.complete(req);
      expect(calls, 3);
    });

    test('I2: billed answers that fail (max_tokens, refusal, empty) still count in the month\'s usage', () async {
      for (final m in [
        message([{'type': 'text', 'text': '{"cut'}], stop: 'max_tokens'),
        message([], stop: 'refusal'),
        message([{'type': 'thinking', 'thinking': ''}]),
      ]) {
        await expectLater(provider(MockClient((_) async => json(m))).complete(req), throwsA(isA<ProviderError>()));
      }
      final u = await repo.usage('claude', 'claude-sonnet-5-5', '2026-12');
      expect(u.inputTokens, 3600);
      expect(u.outputTokens, 1020);
    });
  });
}
