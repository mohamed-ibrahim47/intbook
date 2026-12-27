import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/concept_map.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/asker.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:intbook/engine/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_provider.dart';
import 'post_writer_test.dart' show book, texts;

final _prompts = Prompts.fromStrings({askTask: 'ASK'}, {askTask: {}});

String _answer({bool found = true, String text = 'The leader takes it.', List<(int, String)> quotes = const [(1, 'all writes go to the leader first')]}) =>
    jsonEncode({
      'found': found,
      'answer': text,
      'citations': [for (final (u, q) in quotes) {'unit': u, 'quote': q}]
    });

class _Failing implements AiProvider {
  _Failing(this.error);
  final Object error;
  @override
  String get id => 'x';
  @override
  Future<AiResponse> complete(AiRequest r) async => throw error;
  @override
  Future<bool> validateKey() async => true;
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  late Concept leader;

  setUp(() async {
    repo = Repository(await openIntbookDb(inMemoryDatabasePath));
    await repo.saveBook(book(), filePath: 'k');
    await repo.saveChapterConcepts('k', 0, const [RawConcept(name: 'Leader', summary: 'takes writes', prerequisites: [], units: [1])]);
    leader = (await repo.loadMap()).concepts['k:leader']!;
  });
  tearDown(() => repo.db.close());

  Asker asker(AiProvider p) => Asker(provider: p, prompts: _prompts, repo: repo, now: () => DateTime.utc(2026, 12, 27));

  test('one cheap request with the question, the idea’s pages and the pages that share its words', () async {
    final ai = FakeProvider({askTask: [_answer()]});
    final r = await asker(ai).ask(leader, '  Do followers apply writes in the same order?  ');
    final sent = ai.requests.single;
    expect(sent.tier, ModelTier.cheap);
    expect(sent.user, contains('QUESTION\nDo followers apply writes in the same order?\n'));
    expect(sent.user, contains('<<unit 1 | p. 11>>')); // the idea's own page
    expect(sent.user, contains('<<unit 3 | p. 13>>')); // "Followers take the log…"
    expect(sent.user, isNot(contains(texts[4]))); // shares no word
    expect(r.answer!.title, 'Do followers apply writes in the same order?');
  });

  test('the answer is kept in the thread, not in the feed', () async {
    final r = await asker(FakeProvider({askTask: [_answer()]})).ask(leader, 'Who takes writes?');
    expect(r.answer!.kind, PostKind.answer);
    expect(r.answer!.citations.single.unit, 1);
    expect((await repo.threadPosts('k:leader')).single, r.answer);
    expect(await repo.readyPosts(kinds: PostKind.values), isEmpty);
    expect(await repo.threadSizes(), {'k:leader': 1});
    await repo.dropPost(r.answer!.id);
    expect(await repo.threadPosts('k:leader'), isEmpty);
  });

  test('an answer whose quotes are not in the book is not shown; a bad quote beside a good one is left out', () async {
    var r = await asker(FakeProvider({askTask: [_answer(quotes: [(1, 'followers vote for a new leader')])]})).ask(leader, 'q?');
    expect((r.answer, r.message), (null, notBackedUp));
    expect(await repo.threadPosts('k:leader'), isEmpty);
    r = await asker(FakeProvider({
      askTask: [_answer(quotes: [(1, 'followers vote for a new leader'), (1, 'all writes go to the leader first')])]
    })).ask(leader, 'q?');
    expect(r.answer!.citations.map((c) => c.quote), ['all writes go to the leader first']);
  });

  test('a quote from a page that was not sent does not count', () async {
    final r = await asker(FakeProvider({askTask: [_answer(quotes: [(4, 'Unrelated words about something else')])]})).ask(leader, 'q?');
    expect(r.message, notBackedUp);
  });

  test('"not in these pages" is said plainly', () async {
    final r = await asker(FakeProvider({askTask: [_answer(found: false, text: '', quotes: const [])]})).ask(leader, 'Best pizza?');
    expect((r.answer, r.message), (null, notInPages));
  });

  test('no quota, a refused key, a dead server and a crash each give one line', () async {
    Future<String> said(Object e) async => (await asker(_Failing(e)).ask(leader, 'q?')).message;
    expect(await said(QuotaExhausted('lite', DateTime.utc(2026, 12, 28, 8))), contains('used up. Ask again after'));
    expect(await said(ProviderError('no', status: 403)), contains('refused the key'));
    expect(await said(ProviderError('down', status: 503, transient: true)), contains("Couldn't get an answer"));
    expect(await said(StateError('x')), contains("Couldn't get an answer"));
  });

  test('an empty question sends nothing; a very long one is cut', () async {
    final ai = FakeProvider({askTask: [_answer()]});
    expect((await asker(ai).ask(leader, '   ')).message, isNotEmpty);
    expect(ai.requests, isEmpty);
    expect((await asker(ai).ask(leader, 'a' * 2000)).answer!.title, hasLength(maxQuestion));
  });

  test('an Arabic answer is marked Arabic', () async {
    final r = await asker(FakeProvider({askTask: [_answer(text: 'القائد يستقبل الكتابة.')]})).ask(leader, 'من يستقبل الكتابة؟');
    expect(r.answer!.language, 'ar');
  });

  test('question words: no fillers, no plural s, setting names whole', () {
    expect(questionWords('What does acks=all do for the followers?'), {'acks', 'follower'});
    expect(questionWords('Why is replica.lag.time.max.ms a loss?'), {'replica.lag.time.max.ms', 'loss'});
    expect(questionWords('100%_sure?'), isNotEmpty);
    expect(questionWords('Kafka topics, class loss, acks'), {'kafka', 'topic', 'class', 'loss', 'acks'});
  });

  test('page search ranks rare words first and takes % and _ literally', () async {
    expect((await repo.searchUnits('k', {'leader', 'append-only'})).first.index, 5);
    expect(await repo.searchUnits('k', {'%', '_'}), isEmpty);
    expect(await repo.searchUnits('k', {'nowhere'}), isEmpty);
  });
}
