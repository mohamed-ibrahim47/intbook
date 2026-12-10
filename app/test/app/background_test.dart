import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/background.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_provider.dart';
import 'app_state_test.dart' show book, models, now, prompts;

class _Throwing implements AiProvider {
  int calls = 0;
  @override
  String get id => 'boom';
  @override
  Future<AiResponse> complete(AiRequest r) async {
    calls++;
    throw StateError('network fell over');
  }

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
    await repo.saveChapterConcepts('k', 0, const [RawConcept(name: 'Log', summary: 's', prerequisites: [], units: [0])]);
    await repo.setBookStatus('k', 'ready');
    await repo.setSetting('matched:k', 'x');
  });
  tearDown(() => repo.db.close());

  Future<AppServices> Function() opener(AiProvider? provider) =>
      () async => AppServices(repo: repo, prompts: prompts, models: models, keys: MemoryKeyStore(), providerOverride: provider, now: () => now);

  test('a refill with a provider writes posts', () async {
    final fake = FakeProvider({
      'write_posts': [
        jsonEncode({
          'items': [
            {
              'concept': 'k:log',
              'post': {'kind': 'text', 'title': 't', 'body': 'b', 'citations': [{'unit': 0, 'quote': 'fact 0 about things'}]},
              'quiz': {'question': 'q', 'options': ['a', 'b'], 'answer': 0, 'explanation': 'e', 'citations': [{'unit': 0, 'quote': 'fact 0 about things'}]},
              'reel': {'title': 'r', 'scenes': [{'caption': 'c', 'narration': 'n'}], 'citations': [{'unit': 0, 'quote': 'fact 0 about things'}]},
            }
          ]
        })
      ]
    });
    expect(await runRefill(opener(fake)), isTrue);
    expect(await repo.countReady(const [PostKind.text, PostKind.carousel]), 1);
  });

  test('no provider: returns true and asks nothing', () async {
    expect(await runRefill(opener(null)), isTrue);
    expect(await repo.countReady(const [PostKind.text, PostKind.carousel]), 0);
  });

  test('a provider that throws: still returns true', () async {
    final boom = _Throwing();
    expect(await runRefill(opener(boom)), isTrue);
    expect(boom.calls, greaterThan(0));
  });

  test('services that fail to open: still returns true', () async {
    expect(await runRefill(() async => throw StateError('no db')), isTrue);
  });
}
