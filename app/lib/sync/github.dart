import 'dart:convert';

import 'package:http/http.dart' as http;

/// A small GitHub client for Claude Code mode (design §5.2): device-flow sign-in and the few REST
/// calls the library sync needs. The token is sent only in the Authorization header and never
/// appears in an error message.
class GitHubError implements Exception {
  GitHubError(this.message, {this.unauthorized = false, this.status});
  final String message;
  final bool unauthorized;
  final int? status;
  @override
  String toString() => 'GitHubError($message)';
}

const _offline = "Couldn't reach GitHub. Check the connection and try again.";
const _expired = 'The code expired. Start again.';

class DeviceCode {
  const DeviceCode({required this.deviceCode, required this.userCode, required this.verificationUri, required this.interval, required this.expiresIn});
  final String deviceCode;

  /// What the reader types on github.com.
  final String userCode;
  final String verificationUri;

  /// Seconds between polls, and until the code expires.
  final int interval;
  final int expiresIn;
}

Future<Map<String, Object?>> _form(http.Client client, String url, Map<String, String> fields) async {
  final http.Response r;
  try {
    r = await client.post(Uri.parse(url), headers: {'Accept': 'application/json'}, body: fields);
  } on Object {
    throw GitHubError(_offline);
  }
  if (r.statusCode >= 500) throw GitHubError('GitHub is having trouble right now. Try again in a minute.');
  try {
    return (jsonDecode(r.body) as Map).cast<String, Object?>();
  } on Object {
    throw GitHubError('GitHub sent an answer IntBook did not understand.');
  }
}

/// Step 1: a code for the reader to enter at [DeviceCode.verificationUri].
Future<DeviceCode> startDeviceFlow(String clientId, {http.Client? client}) async {
  final c = client ?? http.Client();
  final j = await _form(c, 'https://github.com/login/device/code', {'client_id': clientId, 'scope': 'repo'});
  if (j['device_code'] is! String || j['user_code'] is! String) throw GitHubError('GitHub did not start the sign-in. Try again.');
  return DeviceCode(
    deviceCode: j['device_code'] as String,
    userCode: j['user_code'] as String,
    verificationUri: (j['verification_uri'] as String?) ?? 'https://github.com/login/device',
    interval: (j['interval'] as num?)?.toInt() ?? 5,
    expiresIn: (j['expires_in'] as num?)?.toInt() ?? 900,
  );
}

/// Step 2: waits for the reader to approve, then returns the access token.
Future<String> pollDeviceFlow(String clientId, DeviceCode code, {http.Client? client, Future<void> Function(Duration)? wait}) async {
  final c = client ?? http.Client();
  final pause = wait ?? Future<void>.delayed;
  var interval = code.interval, waited = 0;
  while (true) {
    if (waited + interval > code.expiresIn) throw GitHubError(_expired);
    await pause(Duration(seconds: interval));
    waited += interval;
    final j = await _form(c, 'https://github.com/login/oauth/access_token', {
      'client_id': clientId,
      'device_code': code.deviceCode,
      'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
    });
    final token = j['access_token'];
    if (token is String && token.isNotEmpty) return token;
    switch (j['error']) {
      case 'authorization_pending':
        continue;
      case 'slow_down':
        final asked = (j['interval'] as num?)?.toInt() ?? 0;
        interval = asked > interval + 5 ? asked : interval + 5;
      case 'expired_token':
        throw GitHubError(_expired);
      case 'access_denied':
        throw GitHubError('Sign-in was cancelled on GitHub.');
      default:
        throw GitHubError('GitHub sign-in failed. Try again.');
    }
  }
}

/// One repo, through the REST API.
class GitHubRepo {
  GitHubRepo({required this.token, required this.owner, required this.name, http.Client? client}) : _client = client ?? http.Client();

  final String token;
  final String owner;
  final String name;
  final http.Client _client;

  static Map<String, String> _headers(String token) => {
        'Accept': 'application/vnd.github+json',
        'Authorization': 'Bearer $token',
        'X-GitHub-Api-Version': '2022-11-28',
      };

  static Future<http.Response> _send(http.Client c, String token, String method, String path, [Object? body]) async {
    final req = http.Request(method, Uri.parse('https://api.github.com$path'))..headers.addAll(_headers(token));
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    try {
      return await http.Response.fromStream(await c.send(req));
    } on Object {
      throw GitHubError(_offline);
    }
  }

  static Object? _ok(http.Response r) {
    if (r.statusCode == 401) throw GitHubError('Sign in to GitHub again.', unauthorized: true);
    if (r.statusCode == 403 || r.statusCode == 429) throw GitHubError('GitHub is limiting requests right now. Try again later.');
    if (r.statusCode < 200 || r.statusCode >= 300) throw GitHubError('GitHub refused the request (${r.statusCode}).', status: r.statusCode);
    return r.body.isEmpty ? null : jsonDecode(r.body);
  }

  Future<Object?> _call(String method, String path, [Object? body]) async => _ok(await _send(_client, token, method, path, body));

  String get _repo => '/repos/$owner/$name';

  /// The signed-in account's login.
  static Future<String> viewer(String token, {http.Client? client}) async {
    final j = _ok(await _send(client ?? http.Client(), token, 'GET', '/user')) as Map;
    return j['login'] as String;
  }

  /// Creates the private repo with a first commit, or uses one of that name that already exists, but
  /// only if it is private (book text must never land in a public repo). Returns whether it was just
  /// created and its default branch (GitHub lets people pick `master`, `trunk`…).
  Future<({bool created, String branch})> createPrivate() async {
    final r = await _send(_client, token, 'POST', '/user/repos', {
      'name': name,
      'private': true,
      'auto_init': true,
      'description': 'My IntBook library (written by my Claude Code)',
    });
    if (r.statusCode == 422 && r.body.contains('already exists')) {
      final repo = (await _call('GET', _repo)) as Map;
      if (repo['private'] != true) {
        throw GitHubError('You already have a public repo named $name. Rename or delete it on GitHub, then try again.');
      }
      return (created: false, branch: (repo['default_branch'] as String?) ?? 'main');
    }
    final j = _ok(r) as Map;
    return (created: true, branch: (j['default_branch'] as String?) ?? 'main');
  }

  /// Writes [files] (path → bytes) as one commit on [branch]; returns the new commit's sha.
  /// Each file goes up as one blob, so big files are fine (GitHub's limit is 100 MB per file).
  Future<String> commitFiles(Map<String, List<int>> files, String message, {String branch = 'main'}) async {
    Map ref;
    try {
      ref = (await _call('GET', '$_repo/git/ref/heads/$branch')) as Map;
    } on GitHubError catch (e) {
      // An empty repo (no commit yet) has no branch: the Git Data API needs one, the contents API doesn't.
      if (e.status != 409 && e.status != 404) rethrow;
      await _call('PUT', '$_repo/contents/README.md', {
        'message': 'IntBook library',
        'content': base64Encode(utf8.encode('# intbook-library\n\nMy IntBook library, written by my Claude Code.\n')),
        'branch': branch,
      });
      ref = (await _call('GET', '$_repo/git/ref/heads/$branch')) as Map;
    }
    final head = ref['object']['sha'] as String;
    final baseTree = ((await _call('GET', '$_repo/git/commits/$head')) as Map)['tree']['sha'] as String;
    final entries = <Map<String, String>>[];
    for (final e in files.entries) {
      final blob = (await _call('POST', '$_repo/git/blobs', {'content': base64Encode(e.value), 'encoding': 'base64'})) as Map;
      entries.add({'path': e.key, 'mode': '100644', 'type': 'blob', 'sha': blob['sha'] as String});
    }
    final tree = (await _call('POST', '$_repo/git/trees', {'base_tree': baseTree, 'tree': entries})) as Map;
    final commit = (await _call('POST', '$_repo/git/commits', {'message': message, 'tree': tree['sha'], 'parents': [head]})) as Map;
    await _call('PATCH', '$_repo/git/refs/heads/$branch', {'sha': commit['sha']});
    return commit['sha'] as String;
  }

  /// Branch name → head commit sha (first 100 branches).
  Future<Map<String, String>> branchHeads() async => {
        for (final b in (await _call('GET', '$_repo/branches?per_page=100')) as List)
          (b as Map)['name'] as String: (b['commit'] as Map)['sha'] as String
      };

  /// Every file at [commitSha]: path → blob sha. (By sha, so branch names with a slash, like
  /// claude/next-batch, never go into a URL path.)
  Future<Map<String, String>> tree(String commitSha) async {
    final treeSha = ((await _call('GET', '$_repo/git/commits/$commitSha')) as Map)['tree']['sha'] as String;
    final j = (await _call('GET', '$_repo/git/trees/$treeSha?recursive=1')) as Map;
    return {
      for (final e in (j['tree'] as List? ?? const []))
        if ((e as Map)['type'] == 'blob') e['path'] as String: e['sha'] as String
    };
  }

  Future<List<int>> blob(String sha) async {
    final j = (await _call('GET', '$_repo/git/blobs/$sha')) as Map;
    return base64Decode((j['content'] as String).replaceAll(RegExp(r'\s'), ''));
  }
}
