import 'dart:typed_data';

import 'package:intbook/app/app_state.dart';
import 'package:intbook/app/key_store.dart';
import 'package:intbook/app/models_config.dart';
import 'package:intbook/app/services.dart';
import 'package:intbook/core/map_model.dart';
import 'package:intbook/data/repository.dart';
import 'package:intbook/engine/asker.dart';
import 'package:intbook/engine/feed_filler.dart';
import 'package:intbook/engine/prompts.dart';
import 'package:intbook/sync/github.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// An AppState whose actions change its lists in memory and record the calls, so widget tests
/// (which run on a fake clock) never wait on the database.
class FakeAppState extends AppState {
  FakeAppState(super.services,
      {List<FeedItem> feed = const [],
      List<FeedItem> reels = const [],
      List<FeedItem> checks = const [],
      List<FeedItem> pictures = const [],
      List<BookRow> books = const [],
      MapModel? map,
      bool provider = true,
      bool onboarded = true}) {
    this.onboarded = onboarded;
    mapModel = map;
    this.feed = List.of(feed);
    this.checks = List.of(checks);
    this.reels = List.of(reels);
    this.pictures = List.of(pictures);
    this.books = List.of(books);
    hasProvider = provider;
    quotaLine = 'Today 14 / 520 free requests';
  }

  final calls = <String>[];

  @override
  Future<void> refresh() async => calls.add('refresh');

  @override
  Future<void> fill() async => calls.add('fill');

  @override
  void nearEnd({bool reels = false}) => calls.add(reels ? 'near end reels' : 'near end');

  @override
  Future<void> markSeen(String postId) async {
    calls.add('seen $postId');
    feed = [
      for (final f in feed)
        f.post.id == postId ? f.copyWith(seen: true) : f
    ];
    notifyListeners();
  }

  @override
  Future<void> setGotIt(String postId, bool on) async {
    calls.add('got $postId $on');
    feed = [for (final f in feed) f.post.id == postId ? f.copyWith(gotIt: on) : f];
    notifyListeners();
  }

  /// What a thread holds, by concept.
  final threads = <String, List<FeedItem>>{};
  @override
  Future<List<FeedItem>> thread(String conceptId) async => threads[conceptId] ?? const [];

  /// The next answer to a question: it joins the thread unless it is only a message.
  AskResult Function(String question)? onAsk;
  @override
  Future<AskResult> ask(String conceptId, String question) async {
    calls.add('ask $conceptId $question');
    final r = onAsk!(question);
    final a = r.answer;
    if (a != null) {
      threads[conceptId] = [...threads[conceptId] ?? const [], FeedItem(post: a, bookTitle: 'Kafka: The Definitive Guide', conceptName: 'Leader replica', pages: 'p. 112', seen: true)];
      notifyListeners();
    }
    return r;
  }

  @override
  Future<void> removeAnswer(String postId) async {
    calls.add('remove $postId');
    for (final e in threads.entries.toList()) {
      threads[e.key] = [for (final f in e.value) if (f.post.id != postId) f];
    }
    notifyListeners();
  }

  /// The books' files, and what their pages are called.
  final files = <String, String>{};
  @override
  Future<String?> bookFile(String bookId) async => files[bookId];
  @override
  Future<String> pageName(String bookId, int unit) async => 'p. ${unit + 109}';

  @override
  Future<void> pull() async => calls.add('pull');

  @override
  Future<void> setMapBook(String? bookId) async {
    calls.add('map-book $bookId');
    mapBook = bookId;
    notifyListeners();
  }

  @override
  Future<void> answer(String postId, int option) async {
    calls.add('answer $postId $option');
    checks = [
      for (final c in checks)
        c.post.id == postId ? c.copyWith(answered: option) : c
    ];
    notifyListeners();
  }

  @override
  Future<void> answerGuess(String postId, int option) async {
    calls.add('guess $postId $option');
    pictures = [for (final f in pictures) f.post.id == postId ? f.copyWith(answered: option) : f];
    notifyListeners();
  }

  @override
  Future<void> hidePicture(String postId) async {
    calls.add('hide $postId');
    pictures = [for (final f in pictures) if (f.post.id != postId) f];
    notifyListeners();
  }

  @override
  Future<KeyResult> saveKey(String provider, String raw, {String? model, bool webSearch = false}) async {
    calls.add(['key $provider ${cleanKey(raw)}', if (model != null) 'model $model web $webSearch'].join(' '));
    this.provider = provider;
    claudeModel = model ?? claudeModel;
    hasProvider = true;
    notifyListeners();
    return const KeyResult(ok: true, message: 'Key saved.');
  }

  /// What finishGitHubSignIn answers (null = success).
  String? signInResult;

  @override
  Future<DeviceCode> startGitHubSignIn() async {
    calls.add('github start');
    return const DeviceCode(deviceCode: 'd', userCode: 'ABCD-1234', verificationUri: 'https://github.com/login/device', interval: 5, expiresIn: 900);
  }

  @override
  Future<String?> finishGitHubSignIn(DeviceCode code, {Future<void> Function(Duration)? wait}) async {
    calls.add('github finish ${code.userCode}');
    if (signInResult == null) {
      claudeCode = true;
      hasProvider = true;
      notifyListeners();
    }
    return signInResult;
  }

  @override
  Future<void> useGemini() async {
    calls.add('use gemini');
    claudeCode = false;
    provider = 'gemini';
    notifyListeners();
  }

  @override
  Future<void> chooseProvider(String name) async {
    calls.add('provider $name');
    provider = name;
    claudeCode = false;
    notifyListeners();
  }

  @override
  Future<void> setClaudeModel(String model) async {
    calls.add('model $model');
    claudeModel = model;
    notifyListeners();
  }

  @override
  Future<void> setClaudeWebSearch(bool on) async {
    calls.add('web search $on');
    claudeWebSearch = on;
    notifyListeners();
  }

  @override
  Future<void> removeKey(String provider) async {
    calls.add('remove key $provider');
    hasProvider = false;
    notifyListeners();
  }

  @override
  Future<void> setTheme(ThemeChoice choice) async {
    calls.add('theme ${choice.name}');
    themeChoice = choice;
    notifyListeners();
  }

  @override
  Future<void> setLanguage(String code) async {
    calls.add('language $code');
    language = code;
    notifyListeners();
  }

  @override
  Future<Uint8List> exportBytes() async {
    calls.add('export');
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  Future<String> importBytes(List<int> bytes) async {
    calls.add('import ${bytes.length}');
    return 'Library imported.';
  }

  @override
  Future<void> finishOnboarding() async {
    calls.add('onboarded');
    onboarded = true;
    notifyListeners();
  }

  @override
  Future<void> setHistoryMode(bool on) async {
    calls.add('history $on');
    historyMode = on;
    notifyListeners();
  }

  @override
  Future<void> setReelsMuted(bool muted) async {
    calls.add('mute $muted');
    reelsMuted = muted;
    notifyListeners();
  }

  @override
  Future<void> toggleSave(String postId) async {
    calls.add('save $postId');
    feed = [
      for (final f in feed)
        f.post.id == postId ? f.copyWith(saved: !f.saved) : f
    ];
    notifyListeners();
  }

  @override
  Future<String> flag(String postId, String note) async {
    calls.add('flag $postId $note');
    return 'Rewritten from the book.';
  }

  @override
  Future<void> setPaused(String bookId, bool paused) async {
    calls.add('pause $bookId $paused');
    books = [
      for (final b in books)
        b.id == bookId
            ? BookRow(id: b.id, title: b.title, status: b.status, paused: paused, chapters: b.chapters, mappedChapters: b.mappedChapters, concepts: b.concepts, seen: b.seen)
            : b
    ];
    notifyListeners();
  }

  @override
  Future<String?> addBook(String path) async {
    calls.add('add $path');
    return null;
  }

  void setLastFill(FillResult r) => lastFill = r;
}

/// Real services over an in-memory database; open it in setUp (outside the fake clock).
Future<AppServices> testServices({DateTime Function()? now, String githubClientId = ''}) async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  return AppServices(
    repo: Repository(await openIntbookDbForTests()),
    prompts: Prompts.fromStrings({}, {}),
    models: const ModelsConfig(geminiCheap: 'lite', geminiWriter: 'flash', geminiDaily: {'lite': 500, 'flash': 20}, claudeModels: {
      'claude-haiku-5-5': (name: 'Haiku 5.5', inPerM: 0.10, outPerM: 0.50),
      'claude-sonnet-5-5': (name: 'Sonnet 5.5', inPerM: 2.0, outPerM: 10.0),
      'claude-opus-5-5': (name: 'Opus 5.5', inPerM: 4.0, outPerM: 20.0),
    }),
    keys: MemoryKeyStore(),
    now: now,
    githubClientId: githubClientId,
    loadTemplate: () async => const {},
  );
}

Future<Database> openIntbookDbForTests() => databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
