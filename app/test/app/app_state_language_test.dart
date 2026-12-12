import 'package:flutter_test/flutter_test.dart';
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
  setUp(() async => repo = Repository(await openIntbookDb(inMemoryDatabasePath)));
  tearDown(() => repo.db.close());

  test('post language is English until changed, and the choice is kept', () async {
    final s = AppState(AppServices(repo: repo, prompts: prompts, models: models, keys: MemoryKeyStore()));
    await s.refresh();
    expect(s.language, 'en');
    await s.setLanguage('ar');
    expect(s.language, 'ar');
    expect(await repo.setting('language'), 'ar');
    final again = AppState(AppServices(repo: repo, prompts: prompts, models: models, keys: MemoryKeyStore()));
    await again.refresh();
    expect(again.language, 'ar');
  });
}
