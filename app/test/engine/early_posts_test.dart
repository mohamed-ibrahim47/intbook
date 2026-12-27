import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intbook/core/post.dart';
import 'package:intbook/core/text_unit.dart';
import 'package:intbook/data/database.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/feed_filler.dart';
import 'package:intbook/engine/map_builder.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:intbook/engine/provider.dart';
import 'package:intbook/import/extracted_book.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String fact(int i) => 'fact number $i is about the topic at hand';

/// One page per chapter, like a slide deck whose outline lists every slide.
ExtractedBook slides(String id, int n) => ExtractedBook(
      bookId: id,
      title: 'Book $id',
      format: 'pdf',
      units: [for (var i = 0; i < n; i++) TextUnit(bookId: id, index: i, chapter: i, label: 'p. $i', text: '${fact(i)}.')],
      chapters: [for (var i = 0; i < n; i++) Chapter(index: i, title: 'Slide $i', firstUnit: i, lastUnit: i)],
    );

/// Answers by reading the request: one concept per unit, one post per concept.
class _Ai implements AiProvider {
  final tasks = <String>[];
  final mapUnits = <List<int>>[];
  final writes = <({int concepts, ModelTier tier, bool reel})>[];

  /// Throws for a request when set.
  Object? Function(AiRequest r, _Ai ai)? fail;

  @override
  String get id => 'fake';

  @override
  Future<bool> validateKey() async => true;

  @override
  Future<AiResponse> complete(AiRequest r) async {
    tasks.add(r.task);
    if (r.task == 'write_posts') {
      writes.add((concepts: RegExp(r'^- ', multiLine: true).allMatches(r.user).length, tier: r.tier, reel: r.user.contains('reel: yes')));
    }
    final e = fail?.call(r, this);
    if (e != null) throw e;
    final Object answer;
    if (r.task == 'map_chapter') {
      final units = [for (final m in RegExp(r'<<unit (\d+)').allMatches(r.user)) int.parse(m.group(1)!)];
      mapUnits.add(units);
      answer = {
        'concepts': [
          for (final u in units) {'name': 'c$u', 'summary': 's', 'prerequisites': <String>[], 'units': [u]}
        ]
      };
    } else if (r.task == 'write_posts') {
      answer = {
        'items': [
          for (final m in RegExp(r'- (\w+:c(\d+)) \|').allMatches(r.user))
            () {
              final u = int.parse(m.group(2)!);
              final cite = [{'unit': u, 'quote': fact(u)}];
              return {
                'concept': m.group(1),
                'post': {'kind': 'text', 'title': 't', 'body': 'b', 'citations': cite},
                'quiz': {'question': 'q', 'options': ['a', 'b'], 'answer': 0, 'explanation': 'e', 'citations': cite},
                'reel': {'title': 'r', 'scenes': [{'caption': 'c', 'narration': 'n'}], 'citations': cite},
              };
            }()
        ]
      };
    } else {
      answer = {'links': <Object>[]};
    }
    return AiResponse(json: jsonEncode(answer), model: 'm', inputTokens: 1, outputTokens: 1);
  }
}

final prompts = Prompts.fromStrings(
  {'map_chapter': 'M', 'write_posts': 'W', 'match_books': 'X'},
  {'map_chapter': {}, 'write_posts': {}, 'match_books': {}},
);

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Repository repo;
  setUp(() async => repo = Repository(await openIntbookDb(inMemoryDatabasePath)));
  tearDown(() => repo.db.close());

  FeedFiller filler(AiProvider p, {int target = 20, int reels = 2}) =>
      FeedFiller(provider: p, prompts: prompts, repo: repo, target: target, reelTarget: reels);

  test('posts and reels start after the first few chapters, not after the whole map', () async {
    await repo.saveBook(slides('k', 30), filePath: 'k');
    final ai = _Ai();
    final r = await filler(ai).fill();
    final firstWrite = ai.tasks.indexOf('write_posts');
    expect(firstWrite, lessThanOrEqualTo(4), reason: '${ai.tasks}');
    expect(ai.tasks.skip(firstWrite), contains('map_chapter'), reason: 'the rest of the map follows');
    expect(await repo.bookStatus('k'), 'ready');
    expect(r.mappingBooks, isEmpty);
    expect(await repo.countReady(feedKinds), 20);
    expect(await repo.countReady(const [PostKind.reel]), greaterThanOrEqualTo(2));
  });

  test('the first post and reel come from one tiny request to the fast model', () async {
    await repo.saveBook(slides('k', 30), filePath: 'k');
    final ai = _Ai();
    await filler(ai).fill();
    expect(ai.writes.first, (concepts: 1, tier: ModelTier.cheap, reel: true));
    expect(ai.writes[1].concepts, 1);
    expect(ai.writes.skip(2).map((w) => w.tier), everyElement(ModelTier.writer));
  });

  test('a reader who still has posts gets full requests from the writer model', () async {
    await repo.saveBook(slides('k', 30), filePath: 'k');
    await filler(_Ai(), target: 8).fill();
    final ai = _Ai();
    await filler(ai, target: 16, reels: 0).fill();
    expect(ai.writes.map((w) => w.tier), everyElement(ModelTier.writer));
    expect(ai.writes.first.concepts, 4);
  });

  test('a struggling server gets one write per round, not a queue of long waits', () async {
    await repo.saveBook(slides('k', 30), filePath: 'k');
    final ai = _Ai()..fail = (r, _) => r.task == 'write_posts' ? ProviderError('Gemini did not answer', transient: true) : null;
    final r = await filler(ai).fill();
    final tasks = ai.tasks.join(' ');
    expect(tasks, isNot(contains('write_posts write_posts')));
    expect(await repo.bookStatus('k'), 'ready', reason: 'the map goes on meanwhile');
    expect(r.retryable, isTrue);
    expect(await repo.droppedConcepts(), isEmpty);
  });

  test('each step is announced, with the last failure until something works', () async {
    await repo.saveBook(slides('k', 30), filePath: 'k');
    var failures = 1;
    final ai = _Ai()
      ..fail = (r, _) => r.task == 'write_posts' && failures-- > 0 ? ProviderError('Gemini did not answer', transient: true) : null;
    final stages = <FillStage>[];
    await FeedFiller(provider: ai, prompts: prompts, repo: repo, onStage: stages.add).fill();
    expect(stages.first.step, FillStep.reading);
    expect(stages.first.detail, 'Book k');
    final writing = [for (final s in stages) if (s.step == FillStep.writing) s];
    expect(writing.first.detail, 'c0');
    expect(writing.first.trouble, isEmpty);
    expect(writing[1].trouble, contains('did not answer'));
    expect(writing.last.trouble, isEmpty);
    expect(writing.last.others, greaterThan(0));
  });

  test('a map stopped by the quota still teaches what it has', () async {
    await repo.saveBook(slides('k', 30), filePath: 'k');
    final t = DateTime.utc(2026, 12, 26, 8);
    final ai = _Ai()..fail = (r, ai) => r.task == 'map_chapter' && ai.mapUnits.length >= 2 ? QuotaExhausted('m', t) : null;
    final r = await filler(ai).fill();
    expect(r.written, 2);
    expect(r.waitingUntil, t);
    expect(r.mappingBooks, ['k']);
  });

  test('a map stopped by an error still teaches what it has', () async {
    await repo.saveBook(slides('k', 30), filePath: 'k');
    final ai = _Ai()..fail = (r, ai) => r.task == 'map_chapter' && ai.mapUnits.length >= 5 ? ProviderError('down', transient: true) : null;
    final r = await filler(ai).fill();
    expect(r.written, 5);
    expect(r.retryable, isTrue);
  });

  test('a concept whose write fails is tried once per fill while the map goes on', () async {
    await repo.saveBook(slides('k', 30), filePath: 'k');
    var bad = 0;
    final ai = _Ai()
      ..fail = (r, _) => r.task == 'write_posts' && r.user.contains('- k:c0 |') ? (bad++, ProviderError('bad answer')).$2 : null;
    await filler(ai).fill();
    expect(bad, 1);
    expect(await repo.droppedConcepts(), isEmpty);
    expect(await repo.bookStatus('k'), 'ready');
  });

  test('a book paused while its map is being built stops there', () async {
    await repo.saveBook(slides('k', 40), filePath: 'k');
    final ai = _Ai();
    ai.fail = (r, _) {
      if (r.task == 'write_posts') repo.setPaused('k', true);
      return null;
    };
    await filler(ai).fill();
    expect(await repo.bookStatus('k'), 'mapping');
  });

  group('tiny chapters', () {
    Future<_Ai> map(int n) async {
      await repo.saveBook(slides('k', n), filePath: 'k');
      final ai = _Ai();
      await MapBuilder(provider: ai, prompts: prompts, repo: repo).buildAll('k');
      return ai;
    }

    test('a deck with hundreds of one-page chapters is read in groups', () async {
      final ai = await map(337);
      expect(ai.mapUnits.length, 29); // 337 / 12
      expect([for (final u in ai.mapUnits) ...u], List.generate(337, (i) => i));
      expect(await repo.mappedChapterCount('k'), 337);
      expect((await repo.loadMap()).concepts, hasLength(337));
    });

    test('an ordinary book keeps one request per chapter', () async {
      expect((await map(20)).mapUnits, hasLength(20));
    });

    test('a group that fails is retried one chapter at a time', () async {
      await repo.saveBook(slides('k', 100), filePath: 'k');
      final ai = _Ai()..fail = (r, _) => r.user.contains('<<unit 3 |') ? ProviderError('refused') : null;
      final b = MapBuilder(provider: ai, prompts: prompts, repo: repo);
      for (var i = 0; i < 10; i++) {
        try {
          await b.buildAll('k');
          break;
        } on ProviderError {
          // the next fill
        }
      }
      expect(await repo.skippedChapters('k'), [3]);
      expect((await repo.loadMap()).concepts, hasLength(99));
    });
  });
}
