import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/database.dart';
import '../data/repository.dart';
import '../engine/feed_filler.dart';
import '../engine/claude_provider.dart';
import '../engine/gemini_provider.dart';
import '../engine/prompts.dart';
import '../engine/provider.dart';
import '../engine/quota.dart';
import '../import/figure_cutter.dart';
import '../sync/github.dart';
import '../sync/github_config.dart';
import '../sync/library_sync.dart';
import 'book_importer.dart';
import 'key_store.dart';
import 'models_config.dart';

/// Everything the app and the background job need, opened once.
class AppServices {
  AppServices({
    required this.repo,
    required this.prompts,
    required this.models,
    required this.keys,
    this.providerOverride,
    this.httpClient,
    Directory? booksDir,
    Directory? voiceDir,
    Directory? speechCache,
    Directory? figuresDir,
    this.figureCutter,
    DateTime Function()? now,
    this.githubClientId = defaultGithubClientId,
    Future<Map<String, String>> Function()? loadTemplate,
  })  : booksDir = booksDir ?? Directory.systemTemp,
        voiceDir = voiceDir ?? Directory(p.join(Directory.systemTemp.path, 'intbook-no-voice')),
        speechCache = speechCache ?? Directory(p.join(Directory.systemTemp.path, 'intbook-no-speech')),
        figuresDir = figuresDir ?? Directory(p.join(Directory.systemTemp.path, 'intbook-no-figures')),
        now = now ?? DateTime.now,
        loadTemplate = loadTemplate ?? _bundledTemplate;

  final Repository repo;
  final Prompts prompts;
  final ModelsConfig models;
  final KeyStore keys;

  /// Tests inject a provider here; the app builds one from settings and the stored key.
  final AiProvider? providerOverride;

  /// HTTP client for providers (tests pass a mock); null uses the default.
  final http.Client? httpClient;

  /// Where imported book files are kept.
  final Directory booksDir;

  /// Where the downloaded reel voice lives, and the scenes it has read lately.
  final Directory voiceDir, speechCache;

  /// Figures cut out of the books, and what cuts them (null: posts show none).
  final Directory figuresDir;
  final FigureCutter? figureCutter;
  final DateTime Function() now;

  /// The GitHub OAuth App's public client id; empty → Claude Code mode "Needs setup at release".
  final String githubClientId;

  /// library-template/ as path → text (bundled as one asset by tool/sync_engine.dart).
  final Future<Map<String, String>> Function() loadTemplate;

  static Future<Map<String, String>> _bundledTemplate() async =>
      (jsonDecode(await rootBundle.loadString('assets/library_template.json')) as Map).cast<String, String>();

  /// Claude Code mode's link to the reader's private repo, or null when not signed in.
  Future<LibrarySync?> librarySync() async {
    if (await providerName() != 'claude_code') return null;
    final String? token;
    try {
      token = await keys.read('github');
    } on Object {
      return null;
    }
    final owner = await repo.setting('cc:owner');
    if (token == null || token.isEmpty || owner == null) return null;
    return LibrarySync(
      repo: repo,
      remote: GitHubRepo(token: token, owner: owner, name: libraryRepoName, client: httpClient),
      branch: await repo.setting('cc:branch') ?? 'main',
      now: now,
    );
  }

  static Future<AppServices> open() async {
    final docs = await getApplicationDocumentsDirectory();
    final books = Directory(p.join(docs.path, 'books'))..createSync(recursive: true);
    return AppServices(
      repo: Repository(await openIntbookDb(p.join(docs.path, 'intbook.db'))),
      prompts: await Prompts.load(rootBundle),
      models: await ModelsConfig.load(rootBundle),
      keys: SecureKeyStore(),
      booksDir: books,
      voiceDir: Directory(p.join((await getApplicationSupportDirectory()).path, 'voice')),
      speechCache: Directory(p.join((await getTemporaryDirectory()).path, 'speech')),
      figuresDir: Directory(p.join((await getApplicationSupportDirectory()).path, 'figures')),
      figureCutter: BookFigureCutter(),
    );
  }

  /// Which AI writes: 'gemini' (default), 'claude' (API key) or 'claude_code'.
  Future<String> providerName() async => await repo.setting('provider') ?? 'gemini';

  QuotaPlanner geminiQuota() => QuotaPlanner(repo, provider: 'gemini', dailyRequests: models.geminiDaily, now: now);

  /// The in-app provider, or null when none is set up (no key yet, or Claude Code mode).
  Future<AiProvider?> provider() async {
    if (providerOverride != null) return providerOverride;
    switch (await providerName()) {
      case 'gemini':
        final String? key;
        try {
          key = await keys.read('gemini');
        } on Object {
          return null; // e.g. secure storage unreadable after a backup restore
        }
        if (key == null || key.isEmpty) return null;
        return geminiFor(key);
      case 'claude':
        final String? key;
        try {
          key = await keys.read('claude');
        } on Object {
          return null;
        }
        final model = await repo.setting('claude_model');
        if (key == null || key.isEmpty || model == null || !models.claudeModels.containsKey(model)) return null;
        return claudeFor(key, model, webSearch: await repo.setting('claude_web_search') == '1');
      default:
        return null;
    }
  }

  GeminiProvider geminiFor(String key) => GeminiProvider(
        apiKey: key,
        models: {ModelTier.cheap: models.geminiCheap, ModelTier.writer: models.geminiWriter},
        quota: geminiQuota(),
        client: httpClient,
      );

  ClaudeProvider claudeFor(String key, String model, {bool webSearch = false}) =>
      ClaudeProvider(apiKey: key, model: model, repo: repo, client: httpClient, webSearch: webSearch, now: now);

  BookImporter importer() => BookImporter(repo: repo, booksDir: booksDir);

  Future<FeedFiller?> filler({int target = 20, int reelTarget = 5, void Function()? onProgress, void Function(FillStage)? onStage}) async {
    final pr = await provider();
    if (pr == null) return null;
    return FeedFiller(
      provider: pr,
      prompts: prompts,
      repo: repo,
      target: target,
      reelTarget: reelTarget,
      // Follow-ups triple the writing. They are free with Gemini; with a paid Claude key they would break
      // the "≈ $X per book" the reader agreed to (core/cost.dart).
      moreRounds: await providerName() == 'claude' ? 0 : 3,
      onProgress: onProgress,
      onStage: onStage,
    );
  }
}
