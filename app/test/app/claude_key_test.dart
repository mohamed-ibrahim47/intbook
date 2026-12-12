import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/claude_provider.dart';
import 'package:intbook/engine/feed_filler.dart';
import 'package:intbook/engine/gemini_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'app_state_test.dart' show prompts;
import 'claude_usage_test.dart' show claudeModels;

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late MemoryKeyStore keys;
  late AppServices services;
  late AppState state;
  final hits = <String>[];
  var modelsStatus = 200;
  setUp(() async {
    hits.clear();
    modelsStatus = 200;
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    keys = MemoryKeyStore();
    services = AppServices(
      repo: repo,
      prompts: prompts,
      models: claudeModels,
      keys: keys,
      now: () => DateTime.utc(2026, 12, 12, 9),
      httpClient: MockClient((r) async {
        hits.add('${r.method} ${r.url.host}${r.url.path}');
        return http.Response(modelsStatus == 200 ? '{"data":[]}' : '{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}', modelsStatus);
      }),
    );
    state = AppState(services);
  });
  tearDown(() => repo.db.close());

  test('a Claude key needs a model picked first', () async {
    final r = await state.saveKey('claude', 'sk-ant-abc');
    expect(r.ok, isFalse);
    expect(r.message, 'Pick a model first.');
    expect(hits, isEmpty);
  });

  test('saving a Claude key checks it with Anthropic, then stores key, model and the web-search choice', () async {
    final r = await state.saveKey('claude', ' sk-ant-abc\n', model: 'claude-sonnet-5-5', webSearch: true);
    expect(r.ok, isTrue);
    expect(hits, ['GET api.anthropic.com/v1/models']);
    expect(await keys.read('claude'), 'sk-ant-abc');
    expect(await repo.setting('provider'), 'claude');
    expect(await repo.setting('claude_model'), 'claude-sonnet-5-5');
    expect(state.claudeWebSearch, isTrue);
    final p = await services.provider();
    expect(p, isA<ClaudeProvider>().having((c) => c.model, 'model', 'claude-sonnet-5-5').having((c) => c.webSearch, 'webSearch', isTrue));
    expect(state.hasProvider, isTrue);
    expect(state.provider, 'claude');
  });

  test('a key Anthropic refuses is not stored', () async {
    modelsStatus = 401;
    final r = await state.saveKey('claude', 'sk-ant-bad', model: 'claude-haiku-5-5');
    expect(r.ok, isFalse);
    expect(r.message, 'Anthropic did not accept this key. Copy it again from the Claude Console.');
    expect(await keys.read('claude'), isNull);
    expect(await repo.setting('provider'), isNull);
  });

  test('switching between Gemini and Claude uses each one\'s own key', () async {
    await keys.write('gemini', 'AIza-g');
    await keys.write('claude', 'sk-ant-c');
    await repo.setSetting('claude_model', 'claude-opus-5-5');
    await state.chooseProvider('claude');
    expect(await services.provider(), isA<ClaudeProvider>());
    expect(state.hasProvider, isTrue);
    await state.chooseProvider('gemini');
    expect(await services.provider(), isA<GeminiProvider>());
    await state.setClaudeModel('claude-haiku-5-5');
    await state.chooseProvider('claude');
    expect((await services.provider() as ClaudeProvider).model, 'claude-haiku-5-5');
  });

  test('choosing Claude with no key yet: no provider until the key is saved', () async {
    await state.chooseProvider('claude');
    expect(state.provider, 'claude');
    expect(state.hasProvider, isFalse);
  });

  test('a refused key names the service in use', () async {
    await repo.setSetting('provider', 'claude');
    await state.refresh();
    state.lastFill = const FillResult(keyRejected: true);
    expect(state.errorText, 'Claude refused the API key. Check it in Library › Settings.');
  });

  test('web search for history cards can be turned on and off later', () async {
    await state.setClaudeWebSearch(true);
    expect(await repo.setting('claude_web_search'), '1');
    await state.setClaudeWebSearch(false);
    expect(state.claudeWebSearch, isFalse);
  });

  test('no credit left reads as a billing line (M10 review C1)', () async {
    state.lastFill = const FillResult(billing: true, errors: ['x']);
    expect(state.errorText, 'Your Anthropic credit balance is too low. Add credit in the Claude Console.');
  });
}
