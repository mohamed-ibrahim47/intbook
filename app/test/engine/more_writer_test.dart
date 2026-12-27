import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/feed_filler.dart';
import 'package:intbook/engine/more_writer.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:intbook/engine/provider.dart';
import 'package:intbook/engine/regenerator.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'feed_filler_test.dart' show book, cite, fact, items;

final morePrompts = Prompts.fromStrings(
  {'map_chapter': 'M', 'write_posts': 'W', 'match_books': 'X', 'write_more': 'E'},
  {'map_chapter': {}, 'write_posts': {}, 'match_books': {}, 'write_more': {}},
);

/// Answers any request the way a good model would, from the CONCEPTS lines; can be switched off.
class ModelLikeProvider implements AiProvider {
  final requests = <AiRequest>[];
  bool down = false;

  /// Follow-ups quote something the book doesn't say.
  bool misquote = false;

  /// While set, answers wait for it: a slow server.
  Completer<void>? gate;

  @override
  String get id => 'fake';
  @override
  Future<bool> validateKey() async => true;
  @override
  Future<AiResponse> complete(AiRequest r) async {
    requests.add(r);
    await gate?.future;
    if (down) throw ProviderError('Gemini error 503: overloaded', status: 503, transient: true);
    final out = <Map<String, Object?>>[];
    for (final line in r.user.split('\n').where((l) => l.startsWith('- ') && l.contains(' | units: '))) {
      final concept = line.substring(2, line.indexOf(' | '));
      final u = int.parse(RegExp(r'units: (\d+)').firstMatch(line)!.group(1)!);
      final reel = {
        'title': 'r',
        'scenes': [
          {'caption': 'c', 'narration': 'n'}
        ],
        'citations': [cite(u)]
      };
      if (r.task == moreTask) {
        final angles = RegExp(r'angles: ([^|]*) \|').firstMatch(line)!.group(1)!.split(', ');
        out.add({
          'concept': concept,
          'posts': [
            for (final a in angles)
              {
                'angle': a,
                'kind': 'text',
                'title': '$concept $a',
                'body': 'b',
                'citations': [misquote ? {'unit': u, 'quote': 'words that are nowhere in this book at all'} : cite(u)]
              }
          ],
          if (line.contains('reel: yes')) 'reel': reel,
        });
      } else {
        out.add({
          'concept': concept,
          'post': {'kind': 'text', 'title': concept, 'body': 'b', 'citations': [cite(u)]},
          'quiz': {'question': 'q', 'options': ['a', 'b'], 'answer': 0, 'explanation': 'e', 'citations': [cite(u)]},
          if (line.contains('reel: yes')) 'reel': reel,
        });
      }
    }
    return AiResponse(json: items(out), model: 'm', inputTokens: 1, outputTokens: 1);
  }
}

Future<void> readyBook(Repository repo, String id, int n) async {
  await repo.saveBook(book(id, n), filePath: id);
  await repo.saveChapterConcepts(id, 0, [
    for (var i = 0; i < n; i++) RawConcept(name: 'c$i', summary: 's', prerequisites: const [], units: [i])
  ]);
  await repo.setBookStatus(id, 'ready');
  await repo.setSetting('matched:$id', 'x');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late ModelLikeProvider ai;
  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    ai = ModelLikeProvider();
  });
  tearDown(() => repo.db.close());

  FeedFiller filler({int target = 20, int reels = 0, int rounds = 3, void Function()? onProgress}) => FeedFiller(
      provider: ai, prompts: morePrompts, repo: repo, target: target, reelTarget: reels, moreRounds: rounds, onProgress: onProgress);
  Future<List<Post>> ready() => repo.readyPosts(kinds: feedKinds, limit: 999);

  test('a small book fills the feed: half new concepts, half follow-ups', () async {
    await readyBook(repo, 'k', 30);
    final r = await filler().fill();
    final posts = await ready();
    expect(r.written, greaterThanOrEqualTo(20));
    expect(posts.where((p) => p.angle == null), hasLength(10));
    expect(posts.where((p) => p.angle != null), isNotEmpty);
    expect(r.exhausted, isFalse);
  });

  test('reading on and on: every concept gives a lesson and nine follow-ups, then the book is exhausted', () async {
    await readyBook(repo, 'k', 6);
    var shown = 0;
    late FillResult r;
    for (var i = 0; i < 30; i++) {
      r = await filler(target: 10, reels: 2).fill();
      final batch = [...await ready(), ...await repo.readyPosts(kinds: const [PostKind.reel])];
      shown += batch.where((p) => p.kind != PostKind.reel).length;
      for (final p in batch) {
        await repo.markPostSeen(p.id);
      }
      if (r.exhausted && batch.isEmpty) break;
    }
    expect(shown, 6 * 10);
    expect(r.exhausted, isTrue);
    final before = ai.requests.length;
    await filler(target: 10).fill();
    expect(ai.requests, hasLength(before)); // nothing left costs nothing
  });

  test('neighbouring follow-ups are about different concepts, and earlier titles are sent', () async {
    await readyBook(repo, 'k', 4);
    await filler(target: 16).fill();
    final more = (await ready()).where((p) => p.angle != null).toList();
    for (var i = 1; i < more.length; i++) {
      expect(more[i].conceptId, isNot(more[i - 1].conceptId));
    }
    expect(ai.requests.lastWhere((q) => q.task == moreTask).user, contains('already posted: k:c0'));
  });

  test('a follow-up with an invented quote never reaches the feed', () async {
    await readyBook(repo, 'k', 4);
    ai.misquote = true;
    await filler().fill();
    expect((await ready()).where((p) => p.angle != null), isEmpty);
    expect(ai.requests.where((q) => q.task == moreTask).length, lessThanOrEqualTo(maxMoreRequests));
  });

  test('a server that is down stops the follow-ups and loses no round', () async {
    await readyBook(repo, 'k', 2);
    await filler(target: 2, rounds: 0).fill();
    ai
      ..down = true
      ..requests.clear();
    final r = await filler(target: 8).fill();
    expect(r.retryable, isTrue);
    expect(ai.requests, hasLength(1));
    ai.down = false;
    await filler(target: 8).fill();
    expect((await ready()).map((p) => p.angle).toSet(), {null, 'example', 'pitfall', 'why'});
  });

  test('progress is reported after each stored batch', () async {
    await readyBook(repo, 'k', 30);
    var n = 0;
    await filler(onProgress: () => n++).fill();
    expect(n, greaterThan(1));
  });

  test('the angle survives storage, and a flagged follow-up is rewritten as the same angle', () async {
    await readyBook(repo, 'k', 1);
    await filler(target: 4).fill();
    final old = (await ready()).firstWhere((p) => p.angle == 'pitfall');
    expect(Post.fromJson(jsonDecode(jsonEncode(old.toJson())) as Map).angle, 'pitfall');
    final r = await Regenerator(provider: ai, prompts: morePrompts, repo: repo).regenerate(old.id, 'wrong');
    expect(r.fixed, isTrue);
    expect(r.post!.angle, 'pitfall');
    expect(ai.requests.last.user, contains('FLAGGED'));
    expect(ai.requests.last.user, contains(fact(0)));
  });

  test('the shipped prompt and schema know every angle', () async {
    final p = await Prompts.load(rootBundle);
    final all = moreAngles.expand((a) => a).toList();
    for (final a in all) {
      expect(p.system(moreTask), contains('`$a`'));
      expect(angleLabels[a], isNotNull);
    }
    final post = ((((p.schema(moreTask)['properties'] as Map)['items'] as Map)['items'] as Map)['properties'] as Map)['posts'] as Map;
    expect((((post['items'] as Map)['properties'] as Map)['angle'] as Map)['enum'], unorderedEquals(all));
  });
}
