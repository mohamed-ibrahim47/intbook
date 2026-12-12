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

  test('not onboarded until finished, and finished stays finished', () async {
    final repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    addTearDown(repo.db.close);
    AppState make() => AppState(AppServices(repo: repo, prompts: prompts, models: models, keys: MemoryKeyStore()));
    final s = make();
    expect(s.onboarded, isNull); // unknown until the first refresh
    await s.refresh();
    expect(s.onboarded, isFalse);
    await s.finishOnboarding();
    expect(s.onboarded, isTrue);
    final again = make();
    await again.refresh();
    expect(again.onboarded, isTrue);
  });
}
