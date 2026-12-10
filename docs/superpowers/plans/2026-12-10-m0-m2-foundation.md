# IntBook M0–M2 (foundation) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Flutter project whose engine turns a user's PDF/EPUB into cited text units and, with Gemini's free tier, into a per-book concept map with a "what to learn next" order — all tested, no UI yet.

**Architecture:** Pure-Dart `lib/core/` (models, normalising, quote check, ordering, feed-pack JSON) with no Flutter imports; `lib/import/` turns files into text units behind a `PdfSource` interface so tests use fakes; `lib/data/` stores everything in SQLite; `lib/engine/` holds the `AiProvider` interface, the Gemini provider, the quota planner and the map builder. Prompts and JSON schemas live in the repo-root `engine/` folder (shared later with the Claude Code skill) and are copied into `app/assets/engine/`.

**Tech Stack:** Flutter 3.47.6 / Dart 3.13.5 (`D:\dev\flutter`), sqflite (+ sqflite_common_ffi in tests), pdfrx, archive + xml + html (EPUB), http (+ `package:http/testing.dart` MockClient).

**Spec:** `docs/design.md`. Roadmap: `PLAN.md`.

## Global Constraints

- Project root `D:\claude-apps\intbook`; Flutter app in `app/`; package `intbook`; applicationId and namespace `io.github.mohamedibrahim47.intbook`. Android only for now; minSdk 24.
- Before any Flutter command: `export TEMP='D:\dev\tmp' TMP='D:\dev\tmp' GRADLE_USER_HOME='D:\dev\gradle-home' PUB_CACHE='D:\dev\pub-cache'`. Nothing written to C:.
- **No APK builds** in M0–M2 (user rule: no APK until every milestone is done). Verify with `flutter analyze` and `flutter test` only.
- Git: local repo in `D:\claude-apps\intbook`, identity `Mohamed Ibrahim <mohamed.ibrahim0907@gmail.com>` set per repo. No remote, no push. Never commit book files, API keys, `tool/out/`, APKs or keystores.
- `lib/core/` must not import `package:flutter`.
- API keys: only from `flutter_secure_storage` in the app (M8) or the `INTBOOK_GEMINI_KEY` environment variable in live checks. Never logged, never written to files, never in test fixtures.
- Gemini: header `x-goog-api-key`, base `https://generativelanguage.googleapis.com/v1beta`. Models: cheap tier `gemini-3.5-flash-lite`, writer tier `gemini-3.8-flash` (from the official pricing page, 2026-12-10; Task 3 confirms live). Free daily request limits are unverified: start with `gemini-3.5-flash-lite: 500`, `gemini-3.8-flash: 20`; Task 3 updates them.
- Gemini daily quotas reset at **midnight US Pacific time**.
- Map pass may use at most **60%** of a model's daily request limit (the rest keeps the feed flowing).
- One map request carries at most **60,000 characters** of book text; longer chapters are split into consecutive parts.
- Chapters fall back to windows of **20 units** when the book has no outline.
- Citation labels: PDF → printed page label when the PDF has one, else `p. <file page number>` (1-based); EPUB → `§ <chapter title> › <section heading>` (or `§ <chapter title>` when there is no heading).
- A PDF is image-only (rejected) when the average extracted text per page, over the pages sampled, is **< 200 characters**.
- Quotes shorter than **12** characters after normalising never count as grounding.

## Review Focus

- **A quote that crosses a page break** (starts at the bottom of p. 112, ends on p. 113): must count as found. Test in Task 6 (`quote spanning into the next unit is found`).
- **Hyphenation and ligatures from PDF extraction** ("repli-\ncation", "ﬁle", curly quotes): quotes written in clean text must still match. Test in Task 6 (`normalizeForMatch` cases).
- **Prerequisite cycles in the map** (A needs B, B needs A — models do produce these): the feed must still offer something, never an empty "next". Test in Task 10 (`cycle still yields a next concept`).
- **The model citing units outside the chapter it was given** or returning a concept with no units: dropped, never stored. Test in Task 14 (`units outside the chapter are dropped`).
- **Hitting the free daily quota mid-book**: map building pauses until the Pacific-midnight reset and resumes at the same chapter, without redoing finished chapters. Test in Task 14 (`quota exhausted pauses and resumes`).

---

## File map (M0–M2)

```
intbook/
  .gitignore  CLAUDE.md  PROGRESS.md  PLAN.md  docs/design.md
  engine/
    prompts/map_chapter.md          # system prompt for the map pass
    schemas/map_chapter.json        # JSON schema of the map-pass answer
    schemas/feed_pack_map.json      # schema of books/<id>/map.json (feed pack)
    models.json                     # model per provider per tier + daily limits
  app/
    pubspec.yaml
    assets/engine/...               # byte-identical copy of ../engine (tool/sync_engine.dart)
    lib/core/text_unit.dart         # TextUnit, Chapter, Citation
    lib/core/normalize.dart         # normalizeForMatch, conceptKey
    lib/core/quote_check.dart       # checkQuote
    lib/core/concept_map.dart       # Concept, ConceptMap
    lib/core/ordering.dart          # nextConcepts
    lib/core/feed_pack.dart         # map.json (de)serialise + validate
    lib/import/pdf_source.dart      # PdfSource interface + PdfrxSource
    lib/import/pdf_extractor.dart   # extractPdf, chaptersFromOutline, ImageOnlyPdfException
    lib/import/epub_extractor.dart  # extractEpub
    lib/import/extracted_book.dart  # ExtractedBook
    lib/data/database.dart          # openIntbookDb, schema v1
    lib/data/repository.dart        # Repository
    lib/engine/provider.dart        # AiProvider, AiRequest, AiResponse, ModelTier, errors
    lib/engine/pacific_time.dart    # nextPacificMidnight
    lib/engine/quota.dart           # QuotaPlanner, Purpose
    lib/engine/prompts.dart         # Prompts (loads assets/engine)
    lib/engine/gemini_provider.dart # GeminiProvider
    lib/engine/map_builder.dart     # MapBuilder, MapProgress
    test/... (one test file per lib file, plus test/support/fake_provider.dart, fake_pdf_source.dart, epub_fixture.dart)
    tool/sync_engine.dart           # copies ../engine -> assets/engine
    tool/extract_report.dart        # M0 spike: real books -> tool/out/extract-report.md
    tool/gemini_live_check.dart     # M0 spike: live Gemini check (needs INTBOOK_GEMINI_KEY)
```

---

## M0 — Setup and early tests

### Task 1: Project skeleton, engine folder, git

**Files:**
- Create: `app/` (via `flutter create`), `.gitignore`, `CLAUDE.md`, `PROGRESS.md`, `engine/models.json`, `app/tool/sync_engine.dart`
- Test: `app/test/engine_sync_test.dart`

**Interfaces:**
- Produces: `app/assets/engine/` declared as an asset folder in `pubspec.yaml` (all files under it, including subfolders `prompts/`, `schemas/`); `engine/models.json` shape:
  `{"gemini": {"cheap": "gemini-3.5-flash-lite", "writer": "gemini-3.8-flash", "dailyRequests": {"gemini-3.5-flash-lite": 500, "gemini-3.8-flash": 20}}}`

- [ ] **Step 1: Create the Flutter app**

Run (in `D:\claude-apps\intbook`, with the D: exports): `flutter create --org io.github.mohamedibrahim47 --project-name intbook --platforms android app`
Expected: `All done!`. Set `minSdk = 24` in `app/android/app/build.gradle(.kts)`. Replace the counter demo in `lib/main.dart` with a `MaterialApp` showing the text `IntBook` (UI comes in M4); update `test/widget_test.dart` to expect `IntBook`.

- [ ] **Step 2: Add dependencies**

Run in `app/`: `flutter pub add sqflite path path_provider pdfrx archive xml html http` and `flutter pub add --dev sqflite_common_ffi`.
Expected: resolves without errors.

- [ ] **Step 3: `.gitignore`, `CLAUDE.md`, `PROGRESS.md`**

`.gitignore` adds to Flutter's defaults: `*.apk`, `*.aab`, `*.jks`, `*.keystore`, `key.properties`, `keystore.properties`, `**/tool/out/`, `*.pdf`, `*.epub`, `.superpowers/`, `debug-symbols/`.
`CLAUDE.md`: what IntBook is (one paragraph), "read `PROGRESS.md` and `docs/design.md` first", the D: exports, `flutter analyze && flutter test` as the gate, the no-APK rule, never commit books/keys, real test books live in `D:\claude-apps\books` (never copied into the repo).
`PROGRESS.md`: "M0 in progress", a "Decisions made while building" section, a "Spike findings" section (filled by Tasks 2–3).

- [ ] **Step 4: Write the failing sync test** (`test/engine_sync_test.dart`)

```dart
test('assets/engine is a byte-identical copy of ../engine', () {
  final src = Directory('../engine'), dst = Directory('assets/engine');
  final files = src.listSync(recursive: true).whereType<File>().toList();
  expect(files, isNotEmpty);
  for (final f in files) {
    final rel = p.relative(f.path, from: src.path);
    expect(File(p.join(dst.path, rel)).readAsBytesSync(), f.readAsBytesSync(), reason: rel);
  }
});
```

- [ ] **Step 5: Run it** — `flutter test test/engine_sync_test.dart` → FAIL (no `assets/engine`).

- [ ] **Step 6: Write `engine/models.json` (shape above) and `tool/sync_engine.dart`**

`tool/sync_engine.dart` (`dart run tool/sync_engine.dart` from `app/`): deletes `assets/engine/`, copies `../engine/` recursively.

- [ ] **Step 7: Sync and pass** — `dart run tool/sync_engine.dart && flutter analyze && flutter test` → no issues, all PASS.

- [ ] **Step 8: Init git and commit**

```bash
cd /d/claude-apps/intbook && git init -b main
git config user.name "Mohamed Ibrahim" && git config user.email "mohamed.ibrahim0907@gmail.com"
git add -A && git status --short   # check: no pdf/epub/apk/keys listed
git commit -m "chore: flutter skeleton, engine folder, project docs"
```

### Task 2: Spike — text quality of the user's real books

**Files:**
- Create: `app/tool/extract_report.dart` (writes `app/tool/out/extract-report.md`, git-ignored)
- Modify: `PROGRESS.md` (Spike findings)

**Interfaces:**
- Consumes: pdfrx directly (the `PdfSource` interface comes in Task 8; this spike decides what it needs).

- [ ] **Step 1: Write the report tool**

A `flutter test`-runnable script (`flutter test tool/extract_report.dart`) that initialises pdfrx for desktop with its cache/temp folder under `D:\dev\tmp\pdfrx` (never C:) and, for each file below, writes: page count; average / min chars per page; the PDF outline (title + page, first 40 entries); whether pdfrx exposes **printed page labels** (and 5 examples); full text of pages 10, 50 and 120; counts of `ﬁ ﬂ ﬀ`, soft hyphens, `-\n` breaks and curly quotes; extraction time.
Books (absolute paths, read only):
- `D:\claude-apps\books\kafka and event driven\confluent-kafka-definitive-guide-complete.pdf`
- `D:\claude-apps\books\Designing Data Intensive Applications.pdf`
- `D:\claude-apps\books\db\Database Internals.pdf`
For the EPUB `D:\claude-apps\books\Neal Ford - Software architecture - The hard parts.epub`, unzip with `archive` and report: spine length, TOC (nav/ncx) titles, and how many `h1/h2/h3` headings the first 3 chapters contain.

- [ ] **Step 2: Run it** — `flutter test tool/extract_report.dart` → PASS and the report exists.

- [ ] **Step 3: Record findings in `PROGRESS.md`**

Answer in a few lines each: Are code blocks readable? Are headers/footers repeated on every page (they must not create fake matches)? Are page labels available, so the plan's label rule holds? Does the outline give chapters? Any book whose average is near the 200-char image-only threshold? If page labels are not exposed by pdfrx, write the decision "citations use `p. <file page>` in v1" in PROGRESS and keep `PdfSource.pageLabel` returning null.

- [ ] **Step 4: Commit** — `git add app/tool/extract_report.dart PROGRESS.md && git commit -m "spike: text extraction report on real books"`

### Task 3: Spike — Gemini free tier, live

**Files:**
- Create: `app/tool/gemini_live_check.dart`
- Modify: `engine/models.json` (confirmed model ids and limits), `PROGRESS.md`

- [ ] **Step 1: Write the check**

Runs only when `INTBOOK_GEMINI_KEY` is set (otherwise prints "skipped: no key" and exits 0). Steps: `GET /v1beta/models` → list the model ids containing `flash`; one `generateContent` call on each tier model with `generationConfig.responseMimeType = "application/json"` and `responseJsonSchema` = `engine/schemas/map_chapter.json` (create a draft of that schema now, final in Task 14) and ~2,000 characters of DDIA chapter 5 text from Task 2's output; print the parsed JSON, `usageMetadata`, latency and response headers. Never print the key.

- [ ] **Step 2: Ask the user for a key and run it**

The user creates a free key at Google AI Studio and runs `! INTBOOK_GEMINI_KEY=<key> flutter test tool/gemini_live_check.dart` themselves (the key never enters the transcript or a file). If they decline, record "live check not run" in PROGRESS and keep the defaults.

- [ ] **Step 3: Record findings**

In `PROGRESS.md`: exact model ids that worked, whether `responseJsonSchema` was accepted, the free limits shown in AI Studio's rate-limit page for both models (ask the user to read them off), and whether Google Search grounding is available on the free key (needed in M7). Update `engine/models.json` and re-run `dart run tool/sync_engine.dart`.

- [ ] **Step 4: Commit** — `git add -A && git commit -m "spike: live gemini free-tier check"`

---

## M1 — Core engine: books in, text out

### Task 4: Text units, chapters, citations

**Files:**
- Create: `app/lib/core/text_unit.dart`, `app/lib/import/extracted_book.dart`
- Test: `app/test/core/text_unit_test.dart`

**Interfaces:**
- Produces:
  - `class TextUnit { final String bookId; final int index; final int chapter; final String label; final String text; }` — `index` is 0-based and contiguous per book; `label` is the citation label (Global Constraints).
  - `class Chapter { final int index; final String title; final int firstUnit; final int lastUnit; }` (inclusive range)
  - `class Citation { final String bookId; final int unit; final String quote; }`
  - `class ExtractedBook { final String bookId; final String title; final String format; /* 'pdf'|'epub' */ final List<TextUnit> units; final List<Chapter> chapters; }`
  - All four have `toJson()` / `fromJson(Map<String, Object?>)` and value equality.

- [ ] **Step 1: Write failing tests** — `json round trip keeps every field` for each class; `chapters must cover units` : constructing `ExtractedBook` whose chapters leave a gap or overlap throws `ArgumentError`.
- [ ] **Step 2: Run** — `flutter test test/core/text_unit_test.dart` → FAIL (missing classes).
- [ ] **Step 3: Implement** the classes; `ExtractedBook` constructor validates chapters are sorted, contiguous, start at 0 and end at `units.length - 1`.
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** — `git commit -am "feat(core): text units, chapters, citations"` (add new files first).

### Task 5: Normalising text and concept keys

**Files:**
- Create: `app/lib/core/normalize.dart`
- Test: `app/test/core/normalize_test.dart`

**Interfaces:**
- Produces: `String normalizeForMatch(String s)`, `String conceptKey(String name)`

- [ ] **Step 1: Write failing tests**

```dart
expect(normalizeForMatch('The repli-\ncation  factor'), 'the replication factor');
expect(normalizeForMatch('ﬁle ﬂush ﬀ'), 'file flush ff');
expect(normalizeForMatch('“acks=all” — it’s'), '"acks=all" - it\'s');
expect(normalizeForMatch('soft\u00ADhyphen'), 'softhyphen');
expect(normalizeForMatch('  a\t\tb\r\n c '), 'a b c');
expect(conceptKey('Replicas'), 'replica');
expect(conceptKey('In-Sync Replicas (ISR)'), 'in sync replicas isr');
expect(conceptKey('Partitioning Strategies'), 'partitioning strategy');
expect(conceptKey('Kafka Brokers'), 'kafka broker');
expect(conceptKey('Class'), 'class');
expect(conceptKey('  Log   Compaction '), 'log compaction');
```

- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.** `normalizeForMatch`: remove soft hyphens; join `-` + line break between letters; map ligatures `ﬀ ﬁ ﬂ ﬃ ﬄ` → `ff fi fl ffi ffl`; curly single/double quotes → straight; en/em dash → `-`; collapse all whitespace to one space; lowercase; trim. `conceptKey`: lowercase, non-alphanumerics → space, collapse, trim, then singularise **only the last word**: `ies`→`y`; trailing `s` dropped when the word is longer than 3 letters and does not end in `ss`.
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** — `feat(core): text normalising and concept keys`

### Task 6: Quote check

**Files:**
- Create: `app/lib/core/quote_check.dart`
- Test: `app/test/core/quote_check_test.dart`

**Interfaces:**
- Consumes: `TextUnit`, `Citation`, `normalizeForMatch`
- Produces: `enum QuoteVerdict { found, notFound, tooShort, unknownUnit }`;
  `QuoteVerdict checkQuote(Citation c, TextUnit? unit, {TextUnit? next})`;
  `bool allQuotesFound(List<Citation> cs, TextUnit? Function(String bookId, int index) lookup)` — `next` is looked up as `index + 1`.

- [ ] **Step 1: Write failing tests**
  - `exact quote is found`; `quote with different whitespace and a hyphen break is found` (unit text `"The leader waits for all in-sync repli-\ncas"`, quote `"waits for all in-sync replicas"`);
  - `quote spanning into the next unit is found` (unit ends `"...the leader drops the"`, next starts `"follower from the ISR..."`, quote `"the leader drops the follower from the ISR"`);
  - `quote not in the text is notFound`; `11-character quote is tooShort`; `null unit is unknownUnit`;
  - `allQuotesFound` is false when any one citation fails, true when all pass.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** — compare normalised quote against normalised `unit.text + ' ' + next.text`.
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** — `feat(core): quote check against book text`

### Task 7: Feed-pack map file

**Files:**
- Create: `engine/schemas/feed_pack_map.json`, `app/lib/core/concept_map.dart`, `app/lib/core/feed_pack.dart`
- Test: `app/test/core/feed_pack_test.dart`

**Interfaces:**
- Produces:
  - `class Concept { final String id; final String bookId; final String key; final String name; final String summary; final List<int> units; }` — `id` = `'$bookId:$key'`.
  - `class ConceptMap { final Map<String, Concept> concepts; final Map<String, Set<String>> prereqs; /* conceptId -> prerequisite ids */ }` with `ConceptMap.empty()`.
  - `const int feedPackSchemaVersion = 1;`
  - `Map<String, Object?> mapFileToJson(String bookId, ExtractedBook book, ConceptMap map)` → `{"schemaVersion":1,"bookId":..,"title":..,"chapters":[..],"concepts":[{"id","name","summary","units":[..],"prerequisites":[ids]}]}` (only that book's concepts).
  - `ConceptMap mapFileFromJson(Map<String, Object?> json)`; throws `FeedPackError(String message)` on wrong `schemaVersion`, missing fields, or prerequisites naming unknown ids.

- [ ] **Step 1: Write failing tests** — `round trip keeps concepts and prerequisites`; `schemaVersion 2 is rejected with FeedPackError`; `unknown prerequisite id is rejected`; `the JSON validates against engine/schemas/feed_pack_map.json` (check required keys and types by hand in the test; no schema library).
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement** + write the schema file, run `dart run tool/sync_engine.dart`. **Step 4: Run** → PASS (including `engine_sync_test`).
- [ ] **Step 5: Commit** — `feat(core): concept map and feed-pack map file`

### Task 8: PDF extraction

**Files:**
- Create: `app/lib/import/pdf_source.dart`, `app/lib/import/pdf_extractor.dart`, `app/test/support/fake_pdf_source.dart`
- Test: `app/test/import/pdf_extractor_test.dart`

**Interfaces:**
- Consumes: `TextUnit`, `Chapter`, `ExtractedBook`
- Produces:
  - `abstract class PdfSource { int get pageCount; Future<String> pageText(int index); Future<String?> pageLabel(int index); Future<List<OutlineEntry>> outline(); Future<String?> title(); }`
  - `class OutlineEntry { final String title; final int pageIndex; final int depth; }`
  - `class PdfrxSource implements PdfSource { static Future<PdfrxSource> open(String path); Future<void> close(); }` (real implementation; covered by Task 2's tool, not unit tests)
  - `class ImageOnlyPdfException implements Exception { final double avgChars; }`
  - `Future<ExtractedBook> extractPdf(PdfSource src, {required String bookId, required String fallbackTitle})`
  - `List<Chapter> chaptersFromOutline(List<OutlineEntry> outline, int unitCount)`

- [ ] **Step 1: Write failing tests**
  - `chaptersFromOutline uses depth-0 entries` — outline `[('Preface',0,0),('1. Meet Kafka',4,0),('Topics',5,1),('2. Installing',20,0)]`, 30 units → chapters `Preface 0–3`, `1. Meet Kafka 4–19`, `2. Installing 20–29`.
  - `empty outline falls back to 20-unit windows` — 45 units → `0–19, 20–39, 40–44`, titles `Part 1..3`.
  - `outline entries out of order or past the end are ignored`.
  - `labels use printed page labels when present, else p. N` — fake labels `['i','ii','1']` for 3 pages → `i, ii, 1`; null labels → `p. 1, p. 2, p. 3`.
  - `image-only PDF is rejected` — 10 pages of 50 chars each → throws `ImageOnlyPdfException`; pages of 900 chars → ok.
  - `empty pages are kept as units` (indexes stay aligned with page numbers).
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.** Image-only check samples up to 30 evenly spread pages before extracting the rest. Prefix printed labels with `p. ` when they are bare numbers or roman numerals (`p. 112`, `p. xii`).
- [ ] **Step 4: Run** → PASS. **Step 5: Commit** — `feat(import): pdf text units, chapters, image-only check`

### Task 9: EPUB extraction

**Files:**
- Create: `app/lib/import/epub_extractor.dart`, `app/test/support/epub_fixture.dart`
- Test: `app/test/import/epub_extractor_test.dart`

**Interfaces:**
- Produces: `ExtractedBook extractEpub(Uint8List bytes, {required String bookId})`; `class EpubFormatException implements Exception { final String message; }`
- `epub_fixture.dart`: `Uint8List buildEpub({required String title, required List<(String chapterTitle, String xhtmlBody)> chapters})` — builds a valid minimal EPUB 3 zip in memory (mimetype, `META-INF/container.xml`, OPF with spine, nav.xhtml) using `archive`.

- [ ] **Step 1: Write failing tests**
  - `one unit per heading section` — chapter "5. Replication" body `<h2>Leaders</h2><p>a</p><h2>Followers</h2><p>b</p>` → 2 units labelled `§ 5. Replication › Leaders`, `§ 5. Replication › Followers`, both `chapter` = that chapter's index.
  - `chapter without headings is one unit labelled § <chapter title>`.
  - `text before the first heading becomes its own unit labelled § <chapter title>`.
  - `code blocks keep line breaks` — `<pre>a\n  b</pre>` text contains `"a\n  b"`.
  - `title comes from the OPF dc:title`.
  - `not a zip / missing container.xml throws EpubFormatException`.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** with `archive` (unzip), `xml` (container, OPF, nav/ncx titles; fall back to the first heading, then `Chapter N`), `html` (body text; `h1–h3` start sections; `pre` keeps whitespace, other blocks joined with `\n`).
- [ ] **Step 4: Run** → PASS. **Step 5: Commit** — `feat(import): epub sections as text units`

### Task 10: "What's next" ordering

**Files:**
- Create: `app/lib/core/ordering.dart`
- Test: `app/test/core/ordering_test.dart`

**Interfaces:**
- Consumes: `Concept`, `ConceptMap`
- Produces: `List<Concept> nextConcepts(ConceptMap map, Set<String> seen, {required int count, Set<String> pausedBooks = const {}})`

- [ ] **Step 1: Write failing tests**
  - `prerequisites come first` — B needs A, nothing seen → `[A]` first, B only after A is in `seen`.
  - `ready concepts from two books alternate` — books k (k1,k2,k3) and d (d1,d2), no prereqs, count 4 → `k1, d1, k2, d2`.
  - `within a book, earlier first unit comes first`.
  - `seen and paused-book concepts are never returned`.
  - `cycle still yields a next concept` — A↔B, nothing seen, count 1 → returns exactly one of A/B (the one with the earlier first unit).
  - `count larger than available returns all unseen`.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.** Ready = unseen, not paused, every prerequisite seen. Sort each book's ready list by first unit, round-robin across books (book order by id). If fewer than `count` are ready, fill with unseen concepts ordered by (number of unseen prerequisites, first unit) — this is what breaks cycles.
- [ ] **Step 4: Run** → PASS. **Step 5: Commit** — `feat(core): next-concept ordering`

### Task 11: SQLite storage

**Files:**
- Create: `app/lib/data/database.dart`, `app/lib/data/repository.dart`
- Test: `app/test/data/repository_test.dart` (sqflite_common_ffi, in-memory)

**Interfaces:**
- Consumes: `ExtractedBook`, `TextUnit`, `Chapter`, `Concept`, `ConceptMap`, `conceptKey`
- Produces:
  - `Future<Database> openIntbookDb(String path)` — schema v1 tables: `books(id PK, title, format, file_path, added_at, status)` with status in `importing|mapping|ready|paused`; `units(book_id, idx, chapter, label, text, PK(book_id, idx))`; `chapters(book_id, idx, title, first_unit, last_unit, mapped INTEGER, PK(book_id, idx))`; `concepts(id PK, book_id, key, name, summary, UNIQUE(book_id, key))`; `concept_units(concept_id, unit)`; `concept_prereq_names(concept_id, prereq_key)`; `usage(provider, model, window_start, requests, input_tokens, output_tokens, PK(provider, model, window_start))`; `settings(key PK, value)`.
  - `class RawConcept { final String name; final String summary; final List<String> prerequisites; final List<int> units; }`
  - `class Repository { Repository(Database db); Future<void> saveBook(ExtractedBook b, {required String filePath}); Future<String> bookStatus(String bookId); Future<void> setBookStatus(String bookId, String status); Future<List<Chapter>> chapters(String bookId); Future<List<TextUnit>> units(String bookId, {required int from, required int to}); Future<TextUnit?> unit(String bookId, int index); Future<int?> firstUnmappedChapter(String bookId); Future<void> saveChapterConcepts(String bookId, int chapter, List<RawConcept> concepts); Future<ConceptMap> loadMap(); }`

- [ ] **Step 1: Write failing tests**
  - `saveBook stores units and chapters` (read back equal).
  - `saveChapterConcepts merges same key within a book` — chapter 0 gives "Replicas" units [3,4], chapter 1 gives "Replica" units [9] → one concept, name `Replicas`, units [3,4,9]; chapter marked mapped.
  - `prerequisites resolve by key within the same book in loadMap`, including a prerequisite that only appears in a later chapter; unknown names are ignored.
  - `firstUnmappedChapter returns the lowest unmapped index, null when all mapped`.
  - `saveChapterConcepts is atomic` — a concept whose units are empty makes the call throw and nothing from that call is stored.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement** (transactions for each save). **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** — `feat(data): sqlite schema and repository`

---

## M2 — Concept map with Gemini

### Task 12: Provider interface, Pacific reset, quota planner

**Files:**
- Create: `app/lib/engine/provider.dart`, `app/lib/engine/pacific_time.dart`, `app/lib/engine/quota.dart`, `app/test/support/fake_provider.dart`
- Test: `app/test/engine/pacific_time_test.dart`, `app/test/engine/quota_test.dart`

**Interfaces:**
- Produces:
  - `enum ModelTier { cheap, writer }`
  - `class AiRequest { final String task; final String system; final String user; final Map<String, Object?> schema; final ModelTier tier; }`
  - `class AiResponse { final String json; final String model; final int inputTokens; final int outputTokens; }`
  - `abstract class AiProvider { String get id; Future<AiResponse> complete(AiRequest r); Future<bool> validateKey(); }`
  - `class QuotaExhausted implements Exception { final String model; final DateTime resetsAt; }`, `class ProviderError implements Exception { final int? status; final String message; }`
  - `DateTime nextPacificMidnight(DateTime nowUtc)` (UTC result)
  - `enum Purpose { map, posts }`
  - `class QuotaPlanner { QuotaPlanner(Repository repo, {required String provider, required Map<String, int> dailyRequests, double mapShare = 0.6, DateTime Function() now = DateTime.now}); Future<bool> canSpend(String model, Purpose p); Future<void> record(AiResponse r); Future<void> markExhausted(String model); Future<int> requestsToday(String model); DateTime nextReset(); }` — usage rows keyed by `window_start` = the previous Pacific midnight (UTC ISO string). Add `Repository.addUsage(...)` / `Repository.usage(...)` for this.
  - `FakeProvider implements AiProvider` — constructor takes `Map<String, List<String>> answersByTask`; returns them in order; records every request in `requests`; can be told to throw `QuotaExhausted` on the Nth call.

- [ ] **Step 1: Write failing tests**

```dart
expect(nextPacificMidnight(DateTime.utc(2026,12,10,7,59)), DateTime.utc(2026,12,10,8));   // PST
expect(nextPacificMidnight(DateTime.utc(2026,7,1,6,59)),   DateTime.utc(2026,7,1,7));     // PDT
expect(nextPacificMidnight(DateTime.utc(2026,3,8,7,30)),   DateTime.utc(2026,3,8,8));     // night DST starts
expect(nextPacificMidnight(DateTime.utc(2026,3,8,9)),      DateTime.utc(2026,3,9,7));
expect(nextPacificMidnight(DateTime.utc(2026,11,1,6,30)),  DateTime.utc(2026,11,1,7));    // night DST ends
```
  Quota: `map stops at 60% of the daily limit` (limit 10 → 6th map request allowed, 7th refused; posts still allowed to 10); `usage resets after Pacific midnight`; `markExhausted refuses the model until the next reset`.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.** US Pacific DST: starts second Sunday of March 02:00 local, ends first Sunday of November 02:00 local; PST = UTC−8, PDT = UTC−7.
- [ ] **Step 4: Run** → PASS. **Step 5: Commit** — `feat(engine): provider interface and quota planner`

### Task 13: Gemini provider

**Files:**
- Create: `app/lib/engine/gemini_provider.dart`
- Test: `app/test/engine/gemini_provider_test.dart` (MockClient)

**Interfaces:**
- Consumes: `AiProvider`, `AiRequest`, `AiResponse`, `QuotaPlanner`, `QuotaExhausted`, `ProviderError`, `nextPacificMidnight`
- Produces: `class GeminiProvider implements AiProvider { GeminiProvider({required String apiKey, required Map<ModelTier, String> models, required QuotaPlanner quota, http.Client? client, Duration Function(int attempt)? backoff}); }` — `id` = `'gemini'`.

- [ ] **Step 1: Write failing tests**
  - `sends key in header, never in the URL` — request URL has no `key=`; header `x-goog-api-key` equals the key.
  - `body carries system instruction, user text and JSON schema` — `systemInstruction.parts[0].text`, `contents[0].parts[0].text`, `generationConfig.responseMimeType == 'application/json'`, `generationConfig.responseJsonSchema` equal to the request schema.
  - `joins text parts and reads usage` — response with two text parts + `usageMetadata {promptTokenCount: 1200, candidatesTokenCount: 300}` → `json` = joined text, tokens 1200/300, and the planner recorded one request.
  - `per-day 429 throws QuotaExhausted and marks the model` — 429 body whose error details mention a `PerDay` quota id.
  - `per-minute 429 retries then succeeds` — first 429 (per-minute), then 200 → returns the 200's answer; 2 HTTP calls.
  - `writer tier falls back to cheap when writer is exhausted for the day` — planner refuses writer → request goes to the cheap model URL.
  - `planner refusing both models throws QuotaExhausted without any HTTP call`.
  - `validateKey true on 200 from GET /models, false on 400/403`.
  - `the key never appears in exception messages`.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.** Endpoint `POST {base}/models/{model}:generateContent`. Per-minute 429: up to 2 retries using the `RetryInfo` delay when present, else `backoff(attempt)` (default 2 s, 8 s; tests pass zero). Other non-200 → `ProviderError`. Check `canSpend` with `Purpose.map` for `task == 'map_chapter'`, else `Purpose.posts`.
- [ ] **Step 4: Run** → PASS. **Step 5: Commit** — `feat(engine): gemini free-tier provider`

### Task 14: Map pass prompt and map builder

**Files:**
- Create: `engine/prompts/map_chapter.md`, `engine/schemas/map_chapter.json` (final), `app/lib/engine/prompts.dart`, `app/lib/engine/map_builder.dart`
- Test: `app/test/engine/map_builder_test.dart`

**Interfaces:**
- Consumes: `Repository` (Task 11), `AiProvider`, `QuotaExhausted`, `RawConcept`, `TextUnit`
- Produces:
  - `class Prompts { static Future<Prompts> load(AssetBundle bundle); factory Prompts.fromStrings(Map<String, String> systems, Map<String, Map<String, Object?>> schemas); String system(String task); Map<String, Object?> schema(String task); }`
  - `class MapProgress { final String bookId; final int mappedChapters; final int totalChapters; final DateTime? waitingUntil; bool get done; }`
  - `class MapBuilder { MapBuilder({required AiProvider provider, required Prompts prompts, required Repository repo}); Future<MapProgress> buildNext(String bookId); Future<MapProgress> buildAll(String bookId); }` — `buildNext` maps one chapter; `buildAll` loops until done or quota is exhausted.
  - Map-pass user message format, one block per unit: `<<unit {index} | {label}>>\n{text}\n` — this exact marker is what the prompt refers to.

- [ ] **Step 1: Write the prompt and schema**

`map_chapter.json`: object `{concepts: [{name: string, summary: string, prerequisites: string[], units: integer[]}]}`, all fields required.
`map_chapter.md` must say: you get one chapter (or part) of a technical book as numbered units; list the concepts a developer must learn from it (aim 3–12 per chapter part, no trivia); `summary` one sentence, only from the text; `units` = the unit numbers where the concept is actually explained; `prerequisites` = names of concepts a reader needs first, from this book or general CS; use the book's own terms as names; output JSON only. Run `dart run tool/sync_engine.dart`.

- [ ] **Step 2: Write failing tests** (FakeProvider + in-memory repo with a 3-chapter `ExtractedBook`)
  - `maps chapters in order and marks the book ready` — 3 answers → 3 requests, `task == 'map_chapter'`, tier `cheap`, `done == true`, book status `ready`.
  - `user message carries unit markers` — request 1's `user` contains `<<unit 0 | p. 1>>`.
  - `a chapter over 60,000 characters is split into parts` — one chapter of 150,000 chars → 3 requests, concepts from all parts merged.
  - `units outside the chapter are dropped` — answer cites unit 999 and a concept whose only unit is outside → that concept is not stored; other concepts are.
  - `invalid JSON is retried once, then the chapter fails with ProviderError` — book status stays `mapping`, chapter not marked.
  - `quota exhausted pauses and resumes` — fake throws `QuotaExhausted(resetsAt: t)` on call 2 → `buildAll` returns `waitingUntil == t`, `mappedChapters == 1`; a new `buildAll` sends the request for chapter 2 (not chapter 1).
- [ ] **Step 3: Run** → FAIL. **Step 4: Implement.** `buildNext`: set status `mapping`; find `firstUnmappedChapter`; split its units into parts ≤ 60,000 chars (never splitting a unit); one request per part; parse, drop out-of-range units and unit-less concepts, merge parts by `conceptKey`; `saveChapterConcepts`; when none left set `ready`. **Step 5: Run** → PASS.
- [ ] **Step 6: Commit** — `feat(engine): map pass prompt and map builder`

### Task 15: M2 wrap-up — end-to-end check on a real book

**Files:**
- Create: `app/tool/map_live_check.dart`
- Modify: `PROGRESS.md`

- [ ] **Step 1: Write the tool** — with `INTBOOK_GEMINI_KEY` set: extract `Designing Data Intensive Applications.pdf` (Task 8's `PdfrxSource`), store it in a temp SQLite file under `D:\dev\tmp\intbook`, run `MapBuilder.buildAll` on the first 3 chapters only, then write `tool/out/map-report.md`: concepts per chapter with units and prerequisites, first 15 of `nextConcepts(count: 15)`, requests and tokens used. Skips cleanly without a key.
- [ ] **Step 2: User runs it** — `! INTBOOK_GEMINI_KEY=<key> flutter test tool/map_live_check.dart`. Read the report together; note in PROGRESS whether concept names are stable, prerequisites sensible, and units correct (spot-check 5 against the PDF).
- [ ] **Step 3: Full gate** — `flutter analyze && flutter test` → no issues, all PASS.
- [ ] **Step 4: Update PROGRESS** (M0–M2 done, findings, what M3 needs) and **commit** — `chore: m2 live map check and progress`
