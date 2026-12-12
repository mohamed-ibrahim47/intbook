import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/sync/github.dart';
import 'package:intbook/ui/feed_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'app_state_test.dart' show book, models, prompts;

const token = 'gho_SECRETTOKEN123';

/// A fake GitHub: device flow, /user, repo creation and the Git Data API, recording every call.
class FakeGitHub {
  final calls = <String>[];
  final trees = <List<String>>[]; // paths of each committed tree
  bool revoked = false;
  String defaultBranch = 'main';

  http.Response _j(Object b, [int s = 200]) => http.Response(jsonEncode(b), s, headers: {'content-type': 'application/json'});

  late final client = MockClient((r) async {
    calls.add('${r.method} ${r.url.host}${r.url.path}');
    if (r.url.host == 'github.com') {
      if (r.url.path == '/login/device/code') {
        return _j({'device_code': 'd', 'user_code': 'ABCD-1234', 'verification_uri': 'https://github.com/login/device', 'interval': 5, 'expires_in': 900});
      }
      return _j({'access_token': token});
    }
    if (r.url.host != 'api.github.com') return _j({'error': 'unexpected host ${r.url.host}'}, 500);
    if (revoked) return _j({'message': 'Bad credentials'}, 401);
    final path = r.url.path;
    if (path == '/user') return _j({'login': 'me'});
    if (path == '/user/repos') return _j({'name': 'intbook-library', 'default_branch': defaultBranch, 'private': true}, 201);
    if (path.endsWith('/git/ref/heads/$defaultBranch')) return _j({'object': {'sha': 'c0'}});
    if (path.contains('/git/commits/') && r.method == 'GET') return _j({'tree': {'sha': 't0'}});
    if (path.endsWith('/git/blobs')) return _j({'sha': 'b'}, 201);
    if (path.endsWith('/git/trees')) {
      trees.add([for (final e in (jsonDecode(r.body) as Map)['tree'] as List) (e as Map)['path'] as String]);
      return _j({'sha': 't1'}, 201);
    }
    if (path.endsWith('/git/commits')) return _j({'sha': 'c1'}, 201);
    if (path.contains('/git/refs/heads/')) return _j({'object': {'sha': 'c1'}});
    if (path.endsWith('/branches')) return _j([{'name': defaultBranch, 'commit': {'sha': 'c1'}}]);
    if (path.contains('/git/trees/')) return _j({'tree': []});
    return _j({'message': 'Not Found'}, 404);
  });
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late FakeGitHub gh;
  late MemoryKeyStore keys;
  late AppState state;
  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    gh = FakeGitHub();
    keys = MemoryKeyStore();
    state = AppState(AppServices(
      repo: repo,
      prompts: prompts,
      models: models,
      keys: keys,
      httpClient: gh.client,
      githubClientId: 'cid',
      loadTemplate: () async => {'CLAUDE.md': '# lib', '.claude/skills/intbook/SKILL.md': '---\nname: intbook\n---'},
    ));
  });
  tearDown(() => repo.db.close());

  Future<void> signIn() async {
    final code = await state.startGitHubSignIn();
    expect(code.userCode, 'ABCD-1234');
    expect(await state.finishGitHubSignIn(code, wait: (_) async {}), isNull);
    await pumpEventQueue();
    while (state.filling) {
      await pumpEventQueue();
    }
  }

  test('sign-in keeps the token in the key store, creates the repo from the template and switches to Claude Code', () async {
    await repo.saveBook(book('k', 'Kafka Guide'), filePath: 'k');
    await signIn();
    expect(await keys.read('github'), token);
    expect(await repo.setting('provider'), 'claude_code');
    expect(await repo.setting('cc:owner'), 'me');
    for (final r in await repo.db.query('settings')) {
      expect(r['value'], isNot(contains(token)));
    }
    expect(gh.calls, contains('POST api.github.com/user/repos'));
    expect(gh.trees.first, containsAll(['CLAUDE.md', '.claude/skills/intbook/SKILL.md']));
    expect(gh.trees[1], contains('books/k/pages.jsonl')); // the first sync pushed the book's text
    expect(state.hasProvider, isTrue);
    expect(state.claudeCode, isTrue);
  });

  test('in Claude Code mode a fill syncs (push, then pull) and never calls Gemini', () async {
    await signIn();
    gh.calls.clear();
    await repo.setSetting('language', 'ar'); // state changed: a push is due
    await state.fill();
    final api = gh.calls.where((c) => c.contains('api.github.com')).toList();
    expect(api.indexWhere((c) => c.endsWith('/git/trees')), lessThan(api.indexWhere((c) => c.endsWith('/branches'))));
    expect(gh.calls.any((c) => c.contains('generativelanguage')), isFalse);
    expect(state.ccStatus, startsWith('Synced'));
  });

  test('a revoked token: signed out, and the reader is told to sign in again', () async {
    await signIn();
    gh.revoked = true;
    await repo.setSetting('language', 'ar');
    await state.fill();
    expect(await keys.read('github'), isNull);
    expect(state.hasProvider, isFalse);
    expect(state.ccStatus, 'Sign in to GitHub again.');
    final (_, title, text) = emptyReason(state);
    expect((title, text), ('GitHub sign-in needed', 'Sign in to GitHub again in Library › Settings.'));
  });

  test('a sign-in that fails says why and stores nothing', () async {
    final denied = AppState(AppServices(
      repo: repo, prompts: prompts, models: models, keys: keys, githubClientId: 'cid', loadTemplate: () async => {},
      httpClient: MockClient((r) async => http.Response(jsonEncode(r.url.path == '/login/device/code'
          ? {'device_code': 'd', 'user_code': 'U', 'verification_uri': 'v', 'interval': 5, 'expires_in': 900}
          : {'error': 'access_denied'}), 200)),
    ));
    final code = await denied.startGitHubSignIn();
    expect(await denied.finishGitHubSignIn(code, wait: (_) async {}), 'Sign-in was cancelled on GitHub.');
    expect(await keys.read('github'), isNull);
    expect(await repo.setting('provider'), isNull);
  });

  test('the empty feed in Claude Code mode says to run /intbook next', () async {
    await repo.saveBook(book('k', 'Kafka Guide'), filePath: 'k');
    await signIn();
    final (icon, title, text) = emptyReason(state);
    expect(icon, Icons.terminal);
    expect(title, 'Waiting for Claude Code');
    expect(text, 'Run /intbook next in Claude Code, then pull down here.');
    expect(GitHubError, isNotNull);
  });

  test('I6: signing in to a new repo sends the books and state again (M9 review)', () async {
    await repo.saveBook(book('k', 'Kafka Guide'), filePath: 'k');
    await signIn();
    gh.trees.clear();
    await signIn(); // the repo was deleted and made again
    expect(gh.trees.any((t) => t.contains('books/k/pages.jsonl')), isTrue);
  });

  test('I7: a repo whose default branch is not main works (M9 review)', () async {
    gh.defaultBranch = 'trunk';
    await repo.saveBook(book('k', 'Kafka Guide'), filePath: 'k');
    await signIn();
    expect(gh.calls, contains('PATCH api.github.com/repos/me/intbook-library/git/refs/heads/trunk'));
    expect(await repo.setting('cc:branch'), 'trunk');
    expect(state.ccStatus, startsWith('Synced'));
  });
}
