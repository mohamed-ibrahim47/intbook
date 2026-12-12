import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intbook/sync/github.dart';

const token = 'gho_SECRETTOKEN123';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

void main() {
  const code = DeviceCode(deviceCode: 'dev123', userCode: 'WDJB-MJHT', verificationUri: 'https://github.com/login/device', interval: 5, expiresIn: 900);

  group('device flow', () {
    test('start asks for the repo scope and returns the code to show', () async {
      late http.Request sent;
      final c = await startDeviceFlow('cid', client: MockClient((r) async {
        sent = r;
        return json({'device_code': 'dev123', 'user_code': 'WDJB-MJHT', 'verification_uri': 'https://github.com/login/device', 'interval': 5, 'expires_in': 900});
      }));
      expect(sent.url.toString(), 'https://github.com/login/device/code');
      expect(sent.headers['Accept'], 'application/json');
      expect(sent.bodyFields, {'client_id': 'cid', 'scope': 'repo'});
      expect((c.userCode, c.verificationUri, c.interval), ('WDJB-MJHT', 'https://github.com/login/device', 5));
    });

    test('polls while pending, backs off 5 s on slow_down, returns the token', () async {
      final answers = [
        {'error': 'authorization_pending'},
        {'error': 'slow_down', 'interval': 10},
        {'error': 'authorization_pending'},
        {'access_token': token, 'token_type': 'bearer', 'scope': 'repo'},
      ];
      final waits = <Duration>[];
      late http.Request last;
      final t = await pollDeviceFlow('cid', code, wait: (d) async => waits.add(d), client: MockClient((r) async {
        last = r;
        return json(answers.removeAt(0));
      }));
      expect(t, token);
      expect(waits, const [Duration(seconds: 5), Duration(seconds: 5), Duration(seconds: 10), Duration(seconds: 10)]);
      expect(last.url.toString(), 'https://github.com/login/oauth/access_token');
      expect(last.bodyFields, {'client_id': 'cid', 'device_code': 'dev123', 'grant_type': 'urn:ietf:params:oauth:grant-type:device_code'});
    });

    for (final (error, message) in [('expired_token', 'The code expired. Start again.'), ('access_denied', 'Sign-in was cancelled on GitHub.')]) {
      test('$error ends with a readable message', () async {
        await expectLater(
          pollDeviceFlow('cid', code, wait: (_) async {}, client: MockClient((_) async => json({'error': error}))),
          throwsA(isA<GitHubError>().having((e) => e.message, 'message', message)),
        );
      });
    }

    test('gives up once the code has expired even if GitHub keeps saying pending', () async {
      var polls = 0;
      const short = DeviceCode(deviceCode: 'd', userCode: 'u', verificationUri: 'v', interval: 5, expiresIn: 20);
      await expectLater(
        pollDeviceFlow('cid', short, wait: (_) async {}, client: MockClient((_) async {
          polls++;
          return json({'error': 'authorization_pending'});
        })),
        throwsA(isA<GitHubError>().having((e) => e.message, 'message', 'The code expired. Start again.')),
      );
      expect(polls, 4);
    });

    test('offline: a readable message', () async {
      await expectLater(
        startDeviceFlow('cid', client: MockClient((_) async => throw const SocketException('no route'))),
        throwsA(isA<GitHubError>().having((e) => e.message, 'message', "Couldn't reach GitHub. Check the connection and try again.")),
      );
    });
  });

  group('repo', () {
    final calls = <String>[];
    late Map<String, http.Response Function(http.Request)> routes;
    late GitHubRepo repo;
    setUp(() {
      calls.clear();
      routes = {};
      repo = GitHubRepo(token: token, owner: 'me', name: 'intbook-library', client: MockClient((r) async {
        expect(r.headers['Authorization'], 'Bearer $token');
        expect(r.headers['X-GitHub-Api-Version'], '2022-11-28');
        final key = '${r.method} ${r.url.path}${r.url.hasQuery ? '?${r.url.query}' : ''}';
        calls.add(key);
        final h = routes[key];
        if (h == null) return json({'message': 'Not Found'}, 404);
        return h(r);
      }));
    });

    test('viewer is the signed-in login', () async {
      final login = await GitHubRepo.viewer(token, client: MockClient((r) async {
        expect(r.url.toString(), 'https://api.github.com/user');
        return json({'login': 'me'});
      }));
      expect(login, 'me');
    });

    test('createPrivate makes a private repo and says which branch it got (M9 review I7)', () async {
      late Map body;
      routes['POST /user/repos'] = (r) {
        body = jsonDecode(r.body) as Map;
        return json({'name': 'intbook-library', 'default_branch': 'trunk', 'private': true}, 201);
      };
      expect(await repo.createPrivate(), (created: true, branch: 'trunk'));
      expect(body['name'], 'intbook-library');
      expect(body['private'], isTrue);
      expect(body['auto_init'], isTrue);
    });

    test('an existing private repo of that name is used; a public one is refused (M9 review I8)', () async {
      routes['POST /user/repos'] = (_) => json({'message': 'Repository creation failed.', 'errors': [{'message': 'name already exists on this account'}]}, 422);
      routes['GET /repos/me/intbook-library'] = (_) => json({'private': true, 'default_branch': 'main'});
      expect(await repo.createPrivate(), (created: false, branch: 'main'));
      routes['GET /repos/me/intbook-library'] = (_) => json({'private': false, 'default_branch': 'main'});
      await expectLater(repo.createPrivate(), throwsA(isA<GitHubError>().having((e) => e.message, 'message',
          'You already have a public repo named intbook-library. Rename or delete it on GitHub, then try again.')));
    });

    test('commitFiles on an empty repo makes a first commit, then goes on (M9 review I7)', () async {
      var empty = true;
      late Map put;
      routes['GET /repos/me/intbook-library/git/ref/heads/main'] = (_) => empty ? json({'message': 'Git Repository is empty.'}, 409) : json({'object': {'sha': 'c0'}});
      routes['PUT /repos/me/intbook-library/contents/README.md'] = (r) {
        put = jsonDecode(r.body) as Map;
        empty = false;
        return json({'commit': {'sha': 'c0'}}, 201);
      };
      routes['GET /repos/me/intbook-library/git/commits/c0'] = (_) => json({'tree': {'sha': 't0'}});
      routes['POST /repos/me/intbook-library/git/blobs'] = (_) => json({'sha': 'b1'}, 201);
      routes['POST /repos/me/intbook-library/git/trees'] = (_) => json({'sha': 't1'}, 201);
      routes['POST /repos/me/intbook-library/git/commits'] = (_) => json({'sha': 'c1'}, 201);
      routes['PATCH /repos/me/intbook-library/git/refs/heads/main'] = (_) => json({'object': {'sha': 'c1'}});
      expect(await repo.commitFiles({'a.txt': utf8.encode('a')}, 'm'), 'c1');
      expect(put['branch'], 'main');
      expect(utf8.decode(base64Decode(put['content'] as String)), startsWith('# intbook-library'));
    });

    test('commitFiles: blobs, tree on the old tree, commit on the old commit, move the branch', () async {
      final blobs = <String>[];
      late Map tree, commit, ref;
      routes['GET /repos/me/intbook-library/git/ref/heads/main'] = (_) => json({'object': {'sha': 'c0'}});
      routes['GET /repos/me/intbook-library/git/commits/c0'] = (_) => json({'tree': {'sha': 't0'}});
      routes['POST /repos/me/intbook-library/git/blobs'] = (r) {
        final b = jsonDecode(r.body) as Map;
        expect(b['encoding'], 'base64');
        blobs.add(utf8.decode(base64Decode(b['content'] as String), allowMalformed: true));
        return json({'sha': 'b${blobs.length}'}, 201);
      };
      routes['POST /repos/me/intbook-library/git/trees'] = (r) {
        tree = jsonDecode(r.body) as Map;
        return json({'sha': 't1'}, 201);
      };
      routes['POST /repos/me/intbook-library/git/commits'] = (r) {
        commit = jsonDecode(r.body) as Map;
        return json({'sha': 'c1'}, 201);
      };
      routes['PATCH /repos/me/intbook-library/git/refs/heads/main'] = (r) {
        ref = jsonDecode(r.body) as Map;
        return json({'object': {'sha': 'c1'}});
      };
      final big = 'x' * (3 << 20); // a big book's pages.jsonl goes as one blob
      final sha = await repo.commitFiles({'state/settings.json': utf8.encode('{"language":"en"}'), 'books/k/pages.jsonl': utf8.encode(big)}, 'app: sync');
      expect(sha, 'c1');
      expect(blobs, ['{"language":"en"}', big]);
      expect(tree['base_tree'], 't0');
      expect(tree['tree'], [
        {'path': 'state/settings.json', 'mode': '100644', 'type': 'blob', 'sha': 'b1'},
        {'path': 'books/k/pages.jsonl', 'mode': '100644', 'type': 'blob', 'sha': 'b2'},
      ]);
      expect(commit, {'message': 'app: sync', 'tree': 't1', 'parents': ['c0']});
      expect(ref, {'sha': 'c1'});
      expect(calls.where((c) => c.startsWith('POST') && c.endsWith('/blobs')), hasLength(2));
    });

    test('branch heads, tree by commit, and blob', () async {
      routes['GET /repos/me/intbook-library/branches?per_page=100'] = (_) => json([
            {'name': 'main', 'commit': {'sha': 'm1'}},
            {'name': 'claude/next-batch', 'commit': {'sha': 'n1'}},
          ]);
      routes['GET /repos/me/intbook-library/git/commits/n1'] = (_) => json({'tree': {'sha': 'tn'}});
      routes['GET /repos/me/intbook-library/git/trees/tn?recursive=1'] = (_) => json({'tree': [
            {'path': 'feed', 'type': 'tree', 'sha': 'x'},
            {'path': 'feed/20261212T090000Z.json', 'type': 'blob', 'sha': 'f1'},
          ]});
      routes['GET /repos/me/intbook-library/git/blobs/f1'] = (_) => json({'content': '${base64Encode(utf8.encode('{"a":1}')).substring(0, 4)}\n${base64Encode(utf8.encode('{"a":1}')).substring(4)}', 'encoding': 'base64'});
      expect(await repo.branchHeads(), {'main': 'm1', 'claude/next-batch': 'n1'});
      expect(await repo.tree('n1'), {'feed/20261212T090000Z.json': 'f1'});
      expect(utf8.decode(await repo.blob('f1')), '{"a":1}');
    });

    test('401: unauthorized, and no message ever holds the token', () async {
      routes['GET /repos/me/intbook-library/branches?per_page=100'] = (_) => json({'message': 'Bad credentials $token'}, 401);
      try {
        await repo.branchHeads();
        fail('should throw');
      } on GitHubError catch (e) {
        expect(e.unauthorized, isTrue);
        expect(e.message, 'Sign in to GitHub again.');
        expect(e.toString(), isNot(contains(token)));
      }
      routes['GET /repos/me/intbook-library/git/blobs/zz'] = (_) => json({'message': 'boom $token'}, 500);
      await expectLater(repo.blob('zz'), throwsA(isA<GitHubError>().having((e) => e.toString(), 'text', isNot(contains(token)))));
      expect(calls.every((c) => !c.contains(token)), isTrue);
    });
  });
}
