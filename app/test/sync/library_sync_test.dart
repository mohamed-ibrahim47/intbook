import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/book_pictures.dart';
import 'package:intbook/core/feed_pack.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/sync/github.dart';
import 'package:intbook/sync/library_sync.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../app/app_state_test.dart' show book, post;

/// An in-memory repo: branches of path → bytes; blob sha = content hash.
class FakeRemote extends GitHubRepo {
  FakeRemote() : super(token: 't', owner: 'me', name: 'intbook-library');
  final branches = <String, Map<String, List<int>>>{'main': {}};
  final commits = <Map<String, List<int>>>[];
  final blobReads = <String>[];

  static String sha(List<int> b) => 'b${base64Url.encode(utf8.encode(base64Encode(b))).hashCode}';

  @override
  Future<String> commitFiles(Map<String, List<int>> files, String message, {String branch = 'main'}) async {
    commits.add(files);
    branches[branch]!.addAll(files);
    return 'c${commits.length}';
  }

  @override
  Future<Map<String, String>> branchHeads() async => {
        for (final e in branches.entries) e.key: 'h${jsonEncode(e.value.map((k, v) => MapEntry(k, sha(v)))).hashCode}'
      };

  @override
  Future<Map<String, String>> tree(String commitSha) async {
    final heads = await branchHeads();
    final branch = heads.entries.firstWhere((e) => e.value == commitSha).key;
    return branches[branch]!.map((k, v) => MapEntry(k, sha(v)));
  }

  /// The next n blob reads fail as if offline.
  int failBlobs = 0;

  @override
  Future<List<int>> blob(String s) async {
    if (failBlobs > 0) {
      failBlobs--;
      throw GitHubError("Couldn't reach GitHub. Check the connection and try again.");
    }
    blobReads.add(s);
    for (final b in branches.values) {
      for (final v in b.values) {
        if (sha(v) == s) return v;
      }
    }
    throw GitHubError('no blob');
  }

  void put(String branch, String path, Object json) => (branches[branch] ??= {})[path] = utf8.encode(jsonEncode(json));
}

Map<String, Object?> mapJson(String bookId) => {
      'schemaVersion': 1,
      'bookId': bookId,
      'title': 'Book $bookId',
      'chapters': [const Chapter(index: 0, title: '1. C', firstUnit: 0, lastUnit: 3).toJson()],
      'concepts': [
        {'id': '$bookId:leader', 'name': 'Leader', 'summary': 's', 'units': [1], 'prerequisites': <String>[]},
        {'id': '$bookId:follower', 'name': 'Follower', 'summary': 's', 'units': [2], 'prerequisites': ['$bookId:leader']},
      ],
    };

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late FakeRemote remote;
  late LibrarySync sync;
  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await repo.saveBook(book('k', 'Kafka Guide'), filePath: 'k');
    remote = FakeRemote();
    sync = LibrarySync(repo: repo, remote: remote);
  });
  tearDown(() => repo.db.close());

  Map<String, Object?> pushed(String path) => jsonDecode(utf8.decode(remote.branches['main']![path]!)) as Map<String, Object?>;

  group('push', () {
    test('sends each book\'s text once (never the book file) and the three state files', () async {
      await repo.setSetting('language', 'ar');
      await repo.setSetting('history', '1');
      await repo.setPaused('k', true);
      final r = await sync.push();
      expect(r.errors, isEmpty);
      final files = remote.commits.single;
      expect(files.keys, unorderedEquals(['books/k/book.json', 'books/k/pages.jsonl', 'state/progress.json', 'state/settings.json', 'state/flags.json']));
      final lines = utf8.decode(files['books/k/pages.jsonl']!).trim().split('\n').map((l) => jsonDecode(l) as Map).toList();
      expect(lines.first, {'unit': 0, 'chapter': 0, 'label': 'p. 110', 'text': 'fact 0 about things'});
      expect(lines, hasLength(4));
      expect(pushed('books/k/book.json'), {'bookId': 'k', 'title': 'Kafka Guide', 'chapters': [{'index': 0, 'title': '1. C', 'firstUnit': 0, 'lastUnit': 3}]});
      expect(pushed('state/settings.json'), {'language': 'ar', 'history': true, 'paused': ['k']});

      await sync.push(); // nothing changed: no new commit
      expect(remote.commits, hasLength(1));
    });

    test('progress: seen, passed, written and the quiz schedule; flags: notes and rejected posts', () async {
      await sync.push(); // the book's text goes up first
      remote.put('main', 'books/k/map.json', mapJson('k'));
      await sync.pull();
      await repo.savePosts([post('k', 'leader', [1])]);
      await repo.markPostSeen('k:leader#text', at: DateTime.utc(2026, 12, 12, 9));
      await repo.recordAnswer('k:leader', true, DateTime.utc(2026, 12, 12, 10));
      await repo.addFlag('k:leader#text', 'the page says three replicas');
      await sync.push();
      final progress = pushed('state/progress.json');
      expect(progress['seen'], ['k:leader']);
      expect(progress['passed'], ['k:leader']);
      expect(progress['written'], ['k:leader']);
      expect((progress['quiz'] as List).single, containsPair('concept', 'k:leader'));
      expect(pushed('state/flags.json')['flags'], [
        {'postId': 'k:leader#text', 'conceptId': 'k:leader', 'kind': 'text', 'note': 'the page says three replicas'}
      ]);
      expect(remote.commits.last.keys, isNot(contains('books/k/pages.jsonl')));
    });
  });

  group('pull', () {
    Post fromPack(String concept, {List<int> units = const [1], String? quote, PostKind kind = PostKind.text}) {
      final p = post('k', concept, units, kind: kind);
      return quote == null
          ? p
          : Post(id: p.id, conceptId: p.conceptId, bookId: 'k', kind: p.kind, language: 'en', source: SourceLabel.book,
              citations: [Citation(bookId: 'k', unit: units.first, quote: quote)], title: p.title, body: 'b', createdAt: p.createdAt);
    }

    test('imports a map and a feed pack; a post whose quote is not on the page is rejected and listed for rewriting', () async {
      remote.put('main', 'books/k/map.json', mapJson('k'));
      remote.put('main', 'feed/20261212T090000Z.json', postsFileToJson('20261212T090000Z', [
        fromPack('leader'),
        fromPack('follower', units: [2], quote: 'a sentence that is nowhere in the book at all'),
      ]));
      final r = await sync.pull();
      expect(r.errors, isEmpty);
      expect((r.maps, r.imported, r.rejected), (1, 1, 1));
      expect((await repo.loadMap()).concepts.keys, containsAll(['k:leader', 'k:follower']));
      expect((await repo.loadMap()).prereqsOf('k:follower'), {'k:leader'});
      expect(await repo.bookStatus('k'), 'ready');
      expect((await repo.readyPosts(kinds: const [PostKind.text])).map((p) => p.id), ['k:leader#text']);
      await sync.push();
      expect(pushed('state/flags.json')['rejected'], [
        {'postId': 'k:follower#text', 'conceptId': 'k:follower', 'kind': 'text', 'reason': 'quote'}
      ]);
    });

    test('a picture post in a pack is refused: only this phone makes those, from the book itself', () async {
      remote.put('main', 'books/k/map.json', mapJson('k'));
      final p = post('k', 'leader', [1], kind: PostKind.figure);
      final picture = Post(id: p.id, conceptId: p.conceptId, bookId: 'k', kind: p.kind, language: 'en', source: p.source, citations: p.citations, title: 't', body: '',
          picture: const BookPicture(unit: 1, type: PictureType.figure, number: '1-1'), createdAt: p.createdAt);
      remote.put('main', 'feed/a.json', postsFileToJson('a', [picture]));
      final r = await sync.pull();
      expect((r.imported, r.rejected), (0, 1));
      expect(r.errors, isEmpty);
      expect(await repo.readyPosts(kinds: const [PostKind.figure]), isEmpty);
    });

    test('a broken pack and a newer-schema pack are skipped with errors, others import, nothing retried', () async {
      remote.put('main', 'books/k/map.json', mapJson('k'));
      remote.branches['main']!['feed/a.json'] = utf8.encode('{not json');
      remote.put('main', 'feed/b.json', {'schemaVersion': 2, 'batchId': 'b', 'posts': []});
      remote.put('main', 'feed/c.json', postsFileToJson('c', [fromPack('leader')]));
      final r = await sync.pull();
      expect(r.imported, 1);
      expect(r.errors, hasLength(2));
      expect(r.errors.join(' '), allOf(contains('feed/a.json'), contains('feed/b.json')));
      remote.put('main', 'feed/d.json', postsFileToJson('d', [fromPack('follower', units: [2])]));
      remote.blobReads.clear();
      final again = await sync.pull();
      expect(again.errors, isEmpty);
      expect(again.imported, 1);
      expect(remote.blobReads, hasLength(1)); // only the new pack was read
    });

    test('the same pack on main and on a claude/... branch imports once; other branches are ignored', () async {
      remote.put('main', 'books/k/map.json', mapJson('k'));
      final pack = postsFileToJson('p', [fromPack('leader')]);
      remote.put('main', 'feed/p.json', pack);
      remote.put('claude/next-batch', 'feed/p.json', pack);
      remote.put('claude/next-batch', 'feed/q.json', postsFileToJson('q', [fromPack('follower', units: [2])]));
      remote.put('feature/x', 'feed/z.json', postsFileToJson('z', [fromPack('follower', units: [2], kind: PostKind.reel)]));
      final r = await sync.pull();
      expect(r.imported, 2);
      expect(r.errors, isEmpty);
      expect((await repo.readyPosts(kinds: PostKind.values)).map((p) => p.id), unorderedEquals(['k:leader#text', 'k:follower#text']));
    });

    test('a rewrite of a flagged post replaces it', () async {
      remote.put('main', 'books/k/map.json', mapJson('k'));
      remote.put('main', 'feed/1.json', postsFileToJson('1', [fromPack('leader')]));
      await sync.pull();
      await repo.addFlag('k:leader#text', 'wrong');
      final fixed = post('k', 'leader', [1]);
      remote.put('main', 'feed/2.json', postsFileToJson('2', [
        Post(id: 'k:leader#text#2', conceptId: fixed.conceptId, bookId: 'k', kind: PostKind.text, language: 'en', source: SourceLabel.book,
            citations: fixed.citations, title: 'Fixed', body: 'b', createdAt: fixed.createdAt),
      ]));
      await sync.pull();
      expect((await repo.readyPosts(kinds: const [PostKind.text])).map((p) => p.title), ['Fixed']);
      expect((await repo.postStatuses(['k:leader#text']))['k:leader#text'], 'flagged');
      await sync.push();
      expect(pushed('state/flags.json')['flags'], isEmpty);
    });

    test('a pack for a book this phone does not have is an error, not a crash', () async {
      remote.put('main', 'books/zz/map.json', mapJson('zz'));
      final r = await sync.pull();
      expect(r.errors.single, contains('books/zz/map.json'));
      expect(FeedPackError, isNotNull);
    });
  });

  group('M9 review fixes', () {
    Post textPost(String concept, {List<int> units = const [1], PostKind kind = PostKind.text, String title = '', String suffix = ''}) {
      final p = post('k', concept, units, kind: kind);
      return Post(id: '${p.id}$suffix', conceptId: p.conceptId, bookId: 'k', kind: kind, language: 'en', source: SourceLabel.book,
          citations: p.citations, title: title.isEmpty ? concept : title, body: 'b', createdAt: p.createdAt,
          slides: kind == PostKind.carousel ? const [Slide(caption: 'a'), Slide(caption: 'b')] : const [],
          quiz: kind == PostKind.quiz ? const Quiz(question: 'q', options: ['x', 'y'], answer: 0, explanation: 'e') : null);
    }

    Map<String, Object?> onMain(String path) => jsonDecode(utf8.decode(remote.branches['main']![path]!)) as Map<String, Object?>;

    test('C1: a map that came on a claude/... branch is pushed to main, so the next session reuses it', () async {
      remote.put('claude/a', 'books/k/map.json', mapJson('k'));
      await sync.pull();
      await sync.push();
      final map = onMain('books/k/map.json');
      expect([for (final c in map['concepts'] as List) (c as Map)['id']], unorderedEquals(['k:leader', 'k:follower']));
    });

    test('C1: a map built in the app (Gemini) is pushed too', () async {
      await repo.saveChapterConcepts('k', 0, const [RawConcept(name: 'Leader', summary: 's', prerequisites: [], units: [1])]);
      await sync.push();
      expect([for (final c in onMain('books/k/map.json')['concepts'] as List) (c as Map)['id']], ['k:leader']);
    });

    test('C1: a second, different map never removes the concepts the phone already has', () async {
      remote.put('main', 'books/k/map.json', mapJson('k'));
      await sync.pull();
      remote.put('claude/b', 'books/k/map.json', {
        ...mapJson('k'),
        'concepts': [
          {'id': 'k:leader replica', 'name': 'Leader replica', 'summary': 's', 'units': [1], 'prerequisites': <String>[]}
        ],
      });
      await sync.pull();
      expect((await repo.loadMap()).concepts.keys, containsAll(['k:leader', 'k:follower', 'k:leader replica']));
    });

    test('I1: a network error while reading a pack changes nothing, and the next pull gets it', () async {
      remote.put('main', 'books/k/map.json', mapJson('k'));
      await sync.pull();
      remote.put('main', 'feed/p.json', postsFileToJson('p', [textPost('leader')]));
      remote.failBlobs = 1;
      await expectLater(sync.pull(), throwsA(isA<GitHubError>()));
      final r = await sync.pull();
      expect(r.imported, 1);
    });

    test('I2: a pack that arrives again as a different file leaves read and saved posts alone', () async {
      remote.put('main', 'books/k/map.json', mapJson('k'));
      remote.put('main', 'feed/p.json', postsFileToJson('p', [textPost('leader')]));
      await sync.pull();
      await repo.markPostSeen('k:leader#text', at: DateTime.utc(2026, 12, 12, 9));
      await repo.toggleSaved('k:leader#text');
      remote.put('claude/x', 'feed/p.json', postsFileToJson('p', [textPost('leader', title: 'Typo fixed')]));
      await sync.pull();
      expect((await repo.postStatuses(['k:leader#text']))['k:leader#text'], 'seen');
      expect(await repo.savedPostIds(), {'k:leader#text'});
      expect((await repo.postById('k:leader#text'))!.title, 'leader');
    });

    test('I3: a failed quick check stays listed when the text post of the same concept passes', () async {
      remote.put('main', 'books/k/map.json', mapJson('k'));
      final badQuiz = textPost('leader', kind: PostKind.quiz);
      remote.put('main', 'feed/p.json', postsFileToJson('p', [
        textPost('leader'),
        Post(id: badQuiz.id, conceptId: badQuiz.conceptId, bookId: 'k', kind: PostKind.quiz, language: 'en', source: SourceLabel.book,
            citations: const [Citation(bookId: 'k', unit: 1, quote: 'words that are not anywhere on that page')], title: 'q', body: '',
            createdAt: badQuiz.createdAt, quiz: badQuiz.quiz),
      ]));
      await sync.pull();
      await sync.push();
      expect([for (final r in onMain('state/flags.json')['rejected'] as List) (r as Map)['postId']], ['k:leader#quiz']);
    });

    test('I4: posts keep the pack order (Claude\'s learning order), not the alphabet', () async {
      remote.put('main', 'books/k/map.json', mapJson('k'));
      remote.put('main', 'feed/p.json', postsFileToJson('p', [textPost('leader'), textPost('follower', units: [2])]));
      await sync.pull();
      expect((await repo.readyPosts(kinds: const [PostKind.text])).map((p) => p.conceptId), ['k:leader', 'k:follower']);
    });

    test('I9: progress lists the concepts that already have a history card', () async {
      remote.put('main', 'books/k/map.json', mapJson('k'));
      await sync.pull();
      await repo.savePosts([Post(id: 'k:leader#history#1', conceptId: 'k:leader', bookId: 'k', kind: PostKind.history, language: 'en',
          source: SourceLabel.general, citations: const [], title: 'h', body: 'b', createdAt: DateTime.utc(2026, 12, 12))]);
      await sync.push();
      expect(onMain('state/progress.json')['history'], ['k:leader']);
    });

    test('I10: flags say the kind; a flagged text post rewritten as a carousel is replaced', () async {
      remote.put('main', 'books/k/map.json', mapJson('k'));
      remote.put('main', 'feed/1.json', postsFileToJson('1', [textPost('leader')]));
      await sync.pull();
      await repo.addFlag('k:leader#text', 'wrong');
      await sync.push();
      expect((onMain('state/flags.json')['flags'] as List).single, containsPair('kind', 'text'));
      remote.put('main', 'feed/2.json', postsFileToJson('2', [textPost('leader', kind: PostKind.carousel, suffix: '#2')]));
      await sync.pull();
      expect((await repo.postStatuses(['k:leader#text']))['k:leader#text'], 'flagged');
      await sync.push();
      expect(onMain('state/flags.json')['flags'], isEmpty);
    });
  });
}
