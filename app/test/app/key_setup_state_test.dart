import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'app_state_test.dart' show models, prompts;

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late MemoryKeyStore keys;
  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    keys = MemoryKeyStore();
  });
  tearDown(() => repo.db.close());

  final seen = <http.Request>[];
  AppState state(Future<http.Response> Function(http.Request) google) {
    seen.clear();
    return AppState(AppServices(
        repo: repo,
        prompts: prompts,
        models: models,
        keys: keys,
        httpClient: MockClient((r) {
          seen.add(r);
          return google(r);
        })));
  }

  http.Response ok() => http.Response(jsonEncode({'models': []}), 200);

  test('the pasted key is trimmed of spaces, quotes and newlines before the check', () async {
    expect(cleanKey('  "AIzaX-1_2"\n'), 'AIzaX-1_2');
    expect(cleanKey("'AIza X'"), 'AIzaX');
    final s = state((_) async => ok());
    await s.saveKey('gemini', '  "AIzaGOOD"\n');
    expect(seen.single.headers['x-goog-api-key'], 'AIzaGOOD');
    expect(await keys.read('gemini'), 'AIzaGOOD');
  });

  test('a good key is saved and turns the AI service on', () async {
    final s = state((_) async => ok());
    await s.refresh();
    expect(s.hasProvider, isFalse);
    final r = await s.saveKey('gemini', 'AIzaGOOD');
    expect(r.ok, isTrue);
    expect(r.message, 'Key saved.');
    expect(s.hasProvider, isTrue);
    expect(await repo.setting('provider'), 'gemini');
  });

  test('a key Google refuses is not saved', () async {
    final s = state((_) async => http.Response(jsonEncode({'error': {'code': 400, 'message': 'API key not valid'}}), 400));
    final r = await s.saveKey('gemini', 'AIzaBAD');
    expect(r.ok, isFalse);
    expect(r.message, 'Google did not accept this key. Copy it again from AI Studio.');
    expect(await keys.read('gemini'), isNull);
  });

  test('offline: says so and saves nothing', () async {
    final s = state((_) async => throw http.ClientException('Failed host lookup'));
    final r = await s.saveKey('gemini', 'AIzaX');
    expect(r.ok, isFalse);
    expect(r.message, "Couldn't reach Google. Check the connection and try again.");
    expect(await keys.read('gemini'), isNull);
  });

  test('an empty paste asks for the key without calling Google', () async {
    final s = state((_) async => ok());
    final r = await s.saveKey('gemini', ' \n ');
    expect(r.ok, isFalse);
    expect(seen, isEmpty);
  });

  test('removing the key turns the AI service off', () async {
    final s = state((_) async => ok());
    await s.saveKey('gemini', 'AIzaGOOD');
    await s.removeKey('gemini');
    expect(await keys.read('gemini'), isNull);
    expect(s.hasProvider, isFalse);
  });

  test('theme: dark by default, the choice is kept', () async {
    final s = state((_) async => ok());
    await s.refresh();
    expect(s.themeChoice, ThemeChoice.dark);
    await s.setTheme(ThemeChoice.light);
    expect(await repo.setting('theme'), 'light');
    final again = state((_) async => ok());
    await again.refresh();
    expect(again.themeChoice, ThemeChoice.light);
  });
}
