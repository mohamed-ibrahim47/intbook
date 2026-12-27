import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/background.dart';
import 'package:intbook/app/book_importer.dart';
import 'package:intbook/app/fill_lease.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/provider.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/epub_fixture.dart';
import '../support/fake_provider.dart';
import 'app_state_test.dart' show book, models, now, post, prompts;

String writeAnswer(String concept, int unit) => writeAnswers([(concept, unit)]);

String writeAnswers(List<(String, int)> items) => jsonEncode({
      'items': [
        for (final (concept, unit) in items)
        {
          'concept': concept,
          'post': {'kind': 'text', 'title': 't', 'body': 'b', 'citations': [{'unit': unit, 'quote': 'fact $unit about things'}]},
          'quiz': {'question': 'q', 'options': ['a', 'b'], 'answer': 0, 'explanation': 'e', 'citations': [{'unit': unit, 'quote': 'fact $unit about things'}]},
          'reel': {'title': 'r', 'scenes': [{'caption': 'c', 'narration': 'n'}], 'citations': [{'unit': unit, 'quote': 'fact $unit about things'}]},
        }
      ]
    });

class _ThrowingKeys implements KeyStore {
  @override
  Future<String?> read(String name) async => throw const FileSystemException('Failed to unwrap key');
  @override
  Future<void> write(String name, String? value) async {}
}

class _Refusing implements AiProvider {
  @override
  String get id => 'refusing';
  @override
  Future<AiResponse> complete(AiRequest r) async => throw ProviderError('API key not valid', status: 400);
  @override
  Future<bool> validateKey() async => false;
}

class _Crashing implements AiProvider {
  @override
  String get id => 'crashing';
  @override
  Future<AiResponse> complete(AiRequest r) async => throw StateError('unexpected');
  @override
  Future<bool> validateKey() async => true;
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;

  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await repo.saveBook(book('k', 'Kafka Guide'), filePath: 'k');
    await repo.saveChapterConcepts('k', 0, const [
      RawConcept(name: 'Leader', summary: 's', prerequisites: [], units: [2, 3]),
      RawConcept(name: 'Log', summary: 's', prerequisites: [], units: [0]),
    ]);
    await repo.setBookStatus('k', 'ready');
    await repo.setSetting('matched:k', 'x');
  });
  tearDown(() => repo.db.close());

  AppServices services({AiProvider? provider, KeyStore? keys, Directory? booksDir}) => AppServices(
      repo: repo, prompts: prompts, models: models, keys: keys ?? MemoryKeyStore(), providerOverride: provider, booksDir: booksDir, now: () => now);

  group('C1: a seen post stays on screen until a pull', () {
    test('markSeen keeps the item in place, marked seen', () async {
      await repo.savePosts([post('k', 'log', [0]), post('k', 'leader', [2])]);
      final s = AppState(services());
      await s.refresh();
      final ids = s.feed.map((f) => f.post.id).toList();
      await s.markSeen(ids.first);
      expect(s.feed.map((f) => f.post.id).toList(), ids);
      expect(s.feed.first.seen, isTrue);
      expect(s.feed.last.seen, isFalse);
    });

    test('Got it marks it and keeps it there; a pull drops seen items', () async {
      await repo.savePosts([post('k', 'log', [0]), post('k', 'leader', [2])]);
      final s = AppState(services());
      await s.refresh();
      final first = s.feed.first.post, second = s.feed.last.post.id;
      await s.setGotIt(first.id, true);
      expect(s.feed.map((f) => (f.post.id, f.gotIt)), [(first.id, true), (second, false)]);
      expect(await repo.seenConcepts(), contains(first.conceptId));
      await s.markSeen(second);
      await s.pull();
      expect(s.feed, isEmpty);
    });
  });

  group('C2: paused books do not count as stock', () {
    test('countReady and readyPosts skip paused books', () async {
      await repo.saveBook(book('a', 'Paused Book'), filePath: 'a');
      await repo.savePosts([for (var i = 0; i < 70; i++) post('a', 'c$i', [0])]);
      await repo.savePosts([post('k', 'log', [0])]);
      await repo.setPaused('a', true);
      expect(await repo.countReady(const [PostKind.text, PostKind.carousel]), 1);
      final s = AppState(services());
      await s.refresh();
      expect(s.feed.map((f) => f.post.bookId), ['k']);
    });

    test('pausing a full book lets the other book get posts', () async {
      await repo.saveBook(book('a', 'Paused Book'), filePath: 'a');
      await repo.savePosts([for (var i = 0; i < 20; i++) post('a', 'c$i', [0])]);
      await repo.savePosts([for (var i = 0; i < 5; i++) post('a', 'r$i', [0], kind: PostKind.reel)]);
      await repo.setPaused('a', true);
      final fake = FakeProvider({'write_posts': [writeAnswer('k:log', 0), writeAnswer('k:leader', 2)]});
      final s = AppState(services(provider: fake));
      await s.fill();
      expect(s.lastFill!.written, greaterThan(0));
    });
  });

  group('I1: one fill at a time', () {
    test('two fills started together send one write request', () async {
      // One answer covers both concepts, so a single fill makes exactly one request.
      final fake = FakeProvider({'write_posts': [writeAnswers([('k:log', 0), ('k:leader', 2)])]});
      final s = AppState(services(provider: fake));
      await Future.wait([s.fill(), s.fill()]);
      expect(fake.requests.where((r) => r.task == 'write_posts'), hasLength(1));
    });

    test('the background job skips while the app holds the lease, runs after it expires', () async {
      final fake = FakeProvider({'write_posts': [writeAnswer('k:log', 0), writeAnswer('k:leader', 2)]});
      expect(await FillLease(repo).acquire('ui', now), isTrue);
      await runRefill(() async => services(provider: fake));
      expect(fake.requests, isEmpty);
      await FillLease(repo).acquire('ui', now.subtract(const Duration(hours: 1)), force: true);
      await runRefill(() async => services(provider: fake));
      expect(fake.requests, isNotEmpty);
    });

    test('a lease is released after the fill', () async {
      final s = AppState(services(provider: FakeProvider({'write_posts': [writeAnswer('k:log', 0)]})));
      await s.fill();
      expect(await FillLease(repo).acquire('background', now), isTrue);
    });
  });

  group('I2: a failed copy is reported and leaves nothing', () {
    test('missing books folder gives a readable ImportError', () async {
      final tmp = Directory.systemTemp.createTempSync('intbook_fix_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final f = File(p.join(tmp.path, 'a.epub'))..writeAsBytesSync(buildEpub(title: 'A', chapters: [('C', '<p>text here</p>')]));
      final store = Directory(p.join(tmp.path, 'missing', 'books'));
      await expectLater(BookImporter(repo: repo, booksDir: store).importFile(f.path),
          throwsA(isA<ImportError>().having((e) => e.message, 'message', contains('could not be saved'))));
      expect((await repo.books()).map((b) => b.id), ['k']);
      final msg = await AppState(services(booksDir: store)).addBook(f.path);
      expect(msg, contains('could not be saved'));
    });
  });

  group('I4: fill errors reach the reader', () {
    test('a refused key shows the key message', () async {
      await repo.setSetting('matched:k', 'x');
      final s = AppState(services(provider: _Refusing()));
      await s.refresh();
      await s.fill();
      expect(s.block, FeedBlock.error);
      expect(s.errorText, contains('key'));
    });

    test('an unexpected exception does not escape fill()', () async {
      final s = AppState(services(provider: _Crashing()));
      await s.refresh();
      await s.fill();
      expect(s.filling, isFalse);
      expect(s.block, FeedBlock.error);
    });
  });

  group('I5: secure storage failures and backups', () {
    test('an unreadable key store counts as no key and refresh still works', () async {
      await repo.savePosts([post('k', 'log', [0])]);
      final s = AppState(services(keys: _ThrowingKeys()));
      await s.refresh();
      expect(s.hasProvider, isFalse);
      expect(s.feed, hasLength(1));
    });

    test('the release manifest may use the network (review M11)', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android.permission.INTERNET'));
    });

    test('Android backup is off (keys and book text stay on the phone)', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android:allowBackup="false"'));
    });
  });
}
