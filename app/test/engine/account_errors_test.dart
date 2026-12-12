import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/feed_filler.dart';
import 'package:intbook/engine/map_builder.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:intbook/engine/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'map_builder_failures_test.dart' show book;

/// Answers every request with the same account error (no credit, or a revoked key).
class _Refusing implements AiProvider {
  _Refusing(this.error);
  final ProviderError Function() error;
  int calls = 0;
  @override
  String get id => 'refusing';
  @override
  Future<AiResponse> complete(AiRequest r) async {
    calls++;
    throw error();
  }

  @override
  Future<bool> validateKey() async => true;
}

ProviderError noCredit() => ProviderError('Your Anthropic credit balance is too low. Add credit in the Claude Console.', status: 400, billing: true);
ProviderError revoked() => ProviderError('invalid x-api-key', status: 401);

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  final prompts = Prompts.fromStrings({'map_chapter': 'S'}, {'map_chapter': {}});
  setUp(() async => repo = Repository(await openIntbookDb(inMemoryDatabasePath)));
  tearDown(() => repo.db.close());

  test('the map pass never counts an account error towards skipping a chapter', () async {
    await repo.saveBook(book(['1. One']), filePath: 'x');
    final b = MapBuilder(provider: _Refusing(noCredit), prompts: prompts, repo: repo);
    for (var i = 0; i < 5; i++) {
      await expectLater(b.buildAll('k'), throwsA(isA<ProviderError>()));
    }
    expect(await repo.skippedChapters('k'), isEmpty);
  });

  for (final (name, err, billing) in [('no credit', noCredit, true), ('revoked key', revoked, false)]) {
    test('$name: the fill stops after the first request and nothing is given up', () async {
      await repo.saveBook(book(['1. One', '2. Two']), filePath: 'x');
      final p = _Refusing(err);
      final f = FeedFiller(provider: p, prompts: prompts, repo: repo);
      FillResult? r;
      for (var i = 0; i < 4; i++) {
        r = await f.fill();
      }
      expect(p.calls, 4); // one request per fill
      expect(r!.billing, billing);
      expect(r.keyRejected, !billing);
      expect(await repo.skippedChapters('k'), isEmpty);
    });
  }
}
