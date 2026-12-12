import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/models_config.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/ui/app_scope.dart';
import 'package:intbook/ui/library_screen.dart';
import 'package:intbook/ui/theme.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'app_state_test.dart' show book, prompts;

const claudeModels = ModelsConfig(geminiCheap: 'lite', geminiWriter: 'flash', geminiDaily: {'lite': 500, 'flash': 20}, claudeModels: {
  'claude-haiku-5-5': (name: 'Haiku 5.5', inPerM: 0.10, outPerM: 0.50),
  'claude-sonnet-5-5': (name: 'Sonnet 5.5', inPerM: 2.0, outPerM: 10.0),
  'claude-opus-5-5': (name: 'Opus 5.5', inPerM: 4.0, outPerM: 20.0),
});

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late AppState state;
  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    final keys = MemoryKeyStore();
    await keys.write('claude', 'sk-ant-x');
    state = AppState(AppServices(repo: repo, prompts: prompts, models: claudeModels, keys: keys, now: () => DateTime.utc(2026, 12, 12, 9)));
  });
  tearDown(() => repo.db.close());

  test('Claude mode: the spent line adds this month\'s usage at each model\'s price', () async {
    await repo.setSetting('provider', 'claude');
    await repo.setSetting('claude_model', 'claude-sonnet-5-5');
    await repo.addUsage('claude', 'claude-sonnet-5-5', '2026-12', inputTokens: 500000, outputTokens: 40000); // $1.00 + $0.40
    await repo.addUsage('claude', 'claude-haiku-5-5', '2026-12', inputTokens: 1000000, outputTokens: 0); // $0.10
    await repo.addUsage('claude', 'claude-sonnet-5-5', '2026-11', inputTokens: 9000000, outputTokens: 0); // last month: not counted
    await state.refresh();
    expect(state.provider, 'claude');
    expect(state.claudeModel, 'claude-sonnet-5-5');
    expect(state.spentLine, r'≈ $1.50 spent this month');
    expect(state.quotaLine, isEmpty);
  });

  test('a book still being read shows what it will cost with the picked model', () async {
    await repo.setSetting('provider', 'claude');
    await repo.setSetting('claude_model', 'claude-opus-5-5');
    await repo.saveBook(book('k', 'Kafka Guide'), filePath: 'k'); // 4 units
    await state.refresh();
    final row = state.books.single;
    expect(row.units, 4);
    expect(state.bookCostLine(row), startsWith('≈ '));
    expect(state.bookCostLine(row), endsWith(' to read with Opus 5.5'));
    await repo.setSetting('provider', 'gemini');
    await state.refresh();
    expect(state.bookCostLine(state.books.single), isEmpty);
  });

  testWidgets('Library: the Claude card shows the model and the spent line', (t) async {
    await t.runAsync(() async {
      await repo.setSetting('provider', 'claude');
      await repo.setSetting('claude_model', 'claude-sonnet-5-5');
      await repo.saveBook(book('k', 'Kafka Guide'), filePath: 'k');
      await state.refresh();
    });
    state.hasProvider = true; // the key wiring is Task 3's (claude_key_test.dart)
    await t.pumpWidget(AppScope(state: state, child: MaterialApp(theme: intbookTheme(Brightness.dark), home: const LibraryScreen())));
    expect(find.text('Claude API · Sonnet 5.5'), findsOneWidget);
    expect(find.text(r'≈ $0.00 spent this month'), findsOneWidget);
    expect(find.textContaining('to read with Sonnet 5.5'), findsOneWidget);
  });
}
