# M4 App shell, theme, Feed + Library — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans (inline). Steps use `- [ ]`.

**Goal:** A runnable app: E3 logo, black/white theme with one violet accent, four bottom tabs, a Feed that shows
ready posts (text + carousel) and marks them seen after 3 s on screen, and a Library to add / pause books and
see map status, progress and today's quota. Generate-ahead also runs in a WorkManager background job.

**Architecture:** `lib/app/` holds services (`AppServices`: db, repo, prompts, key store, provider, filler) and one
`AppState` ChangeNotifier exposed through an `InheritedNotifier` (`AppScope`); screens in `lib/ui/` read it with
`AppScope.of(context)`. No state-management package. Widgets get a `Clock`/fake services in tests.

**Tech Stack:** Flutter Material 3; new packages `file_picker`, `visibility_detector`, `flutter_secure_storage`,
`workmanager`, `crypto`.

**Spec:** `docs/design.md` §5.1 (keys), §5.3.1/6 (import, pause), §5.4 (post look), §5.5 (seen ≥ 3 s, generate ahead,
quota line), §5.8 (tabs, Library, icon E3, theme), mockups `docs/mockups/*.html`.

## Global Constraints

- Theme matches the icon: dark by default (pure black `#000000`, white text), light theme swaps them; one accent
  only (violet: `#8B6CFF` on dark, `#5B3DF5` on light) for progress, the "next" bookmark and primary actions.
- Tabs in this order: Feed · Reels · Map · Library (Reels and Map are placeholders until M5 / M6). Settings opens from Library.
- Seen = a feed post ≥ 60 % visible for ≥ 3 s, or ✓ Got it. Source line on every post: `📖 <book title>, p. 112–115`
  (labels from the cited units; EPUB labels shown as they are).
- API keys only in `flutter_secure_storage`, never logged. Without a key the app still opens and says how to set one up.
- Books: the original file is copied into the app's documents folder; the book id is the first 16 hex chars of the
  file's SHA-256; adding the same file twice says "already in your library".
- Background job: WorkManager periodic task (every 6 h), only on unmetered network + charging; runs one `fill()`.
- Golden tests use fake data and the test font; `flutter analyze && flutter test` stays the gate.

## Review Focus

- **Feed with zero posts** in each situation (no books, map building, waiting for quota, no key) shows a clear message, never a blank screen. Task 4 tests.
- **A post scrolled past quickly** (< 3 s) is not marked seen; one left on screen is marked once. Task 4 test.
- **Importing an image-only PDF, a broken EPUB or a duplicate** shows a message and stores nothing. Task 5 test.
- **Pausing a book** removes its unseen posts from the feed and stops generation for it. Task 5 test.
- **Diagram JSON with many nodes or long labels** still lays out inside its box without overflow errors. Task 3 test.

---

### Task 1: Theme, E3 logo, app shell

**Files:** `app/lib/ui/theme.dart`, `app/lib/ui/logo.dart`, `app/lib/ui/shell.dart`, `app/lib/main.dart`. Tests `app/test/ui/shell_test.dart` (+ goldens).

**Produces:** `ThemeData intbookTheme(Brightness)`, `const accentDark/accentLight`; `class IntBookLogo extends StatelessWidget { size }`
(CustomPainter of icon-v4 E3: viewBox 120, black rounded square rx 28, white ribbon path, white I-bar, white B strokes width 17);
`class HomeShell` with `NavigationBar` of 4 destinations and an `IndexedStack`; tabs take their screens as widgets.

- [ ] Tests: four destinations in order; tapping switches the body; dark theme background is pure black and uses the accent for the selected tab; logo golden; shell golden (dark + light).
- [ ] FAIL → implement → PASS; commit `feat(ui): theme, E3 logo, app shell`.

### Task 2: Services, key store, AppState

**Files:** `app/lib/app/services.dart`, `app/lib/app/app_state.dart`, `app/lib/app/key_store.dart`, `app/lib/app/models_config.dart`; modify `database.dart`, `repository.dart`. Tests `app/test/app/app_state_test.dart`.

**Produces:** `abstract class KeyStore { Future<String?> read(String name); Future<void> write(String name, String? value); }`
+ `SecureKeyStore` (flutter_secure_storage) + `MemoryKeyStore` (tests); `ModelsConfig.fromJson` / `load(bundle)`;
`class AppServices { repo, prompts, models, keys, AiProvider? provider, FeedFiller? filler, DateTime Function() now }`
with `static Future<AppServices> open()` (real) and a test constructor; `class FeedItem { Post post; String bookTitle; String pages; String conceptName; }`;
`class BookRow { id, title, status, paused, mapped, chapters, seen, concepts }`;
`class AppState extends ChangeNotifier { feed, books, quotaLine, filling, lastFill; Future<void> refresh(); Future<void> fill();
markSeen(postId); toggleSave(postId); flag(postId, note); setPaused(bookId, bool); }`.
DB: `posts.saved INTEGER DEFAULT 0`, table `flags(post_id, note, at)`; repo `toggleSaved`, `addFlag`, `bookProgress()`.
`pages` text: one book → "p. 112–115" from first/last cited unit labels ("p. 112" when one; EPUB → first label).

- [ ] Tests: refresh builds feed items with book title + pages; markSeen removes from feed and persists; pause hides that book's posts; quota line "Today 14 / 500 requests" from usage; fill without provider sets a "no key" state and makes no call.
- [ ] FAIL → implement → PASS; commit `feat(app): services, key store, app state`.

### Task 3: Markdown-lite and diagram widgets

**Files:** `app/lib/ui/markdown_lite.dart`, `app/lib/ui/diagram_view.dart`. Tests `app/test/ui/widgets_test.dart` (+ goldens).

**Produces:** `MarkdownLite(String text)` — paragraphs, `#` headings, `-`/`1.` lists, **bold**, *italic*, `inline code`,
fenced code blocks (monospace, horizontal scroll, always LTR); `DiagramView(Diagram, {double height = 220})` — layered
layout (longest-path layers from edges, left→right), boxes with labels (max 2 lines, ellipsis), arrows, highlighted
nodes in the accent colour; `layoutDiagram(Diagram, Size)` → node rects (pure, tested).

- [ ] Tests: fenced code keeps lines; bold/inline code spans; layout puts edge sources left of targets; 12 nodes with 40-char labels fit inside the size (no overlap, no overflow); cycle doesn't loop forever; golden of a 4-node diagram.
- [ ] FAIL → implement → PASS; commit `feat(ui): markdown-lite and diagram view`.

### Task 4: Feed screen

**Files:** `app/lib/ui/feed_screen.dart`, `app/lib/ui/post_card.dart`. Tests `app/test/ui/feed_screen_test.dart` (+ goldens).

**Produces:** `FeedScreen` (pull to refresh → `fill()` then `refresh()`), `PostCard(FeedItem)` — text: title, MarkdownLite body;
carousel: PageView of slides (caption + DiagramView) with dots; footer source line; actions ✓ Got it, 🔖 Save (toggle),
⚠ This is wrong (dialog with a note → `flag`); "What this book adds" badge when `adds`. Seen timer via VisibilityDetector.
Empty states: no provider → "Set up an AI key in Library › Settings"; no books → "Add a book in Library"; maps building →
"Building the map of <book> (3 / 16 chapters)"; waiting → "Today's free quota is used up. More posts after <local time>".

- [ ] Tests: each empty state; text + carousel cards render with source line; Got it marks seen; on screen 3 s → seen once; scrolled away at 1 s → not seen; flag dialog stores note; goldens of a text card and a carousel card.
- [ ] FAIL → implement → PASS; commit `feat(ui): feed screen`.

### Task 5: Library screen and book import

**Files:** `app/lib/app/book_importer.dart`, `app/lib/ui/library_screen.dart`. Tests `app/test/app/book_importer_test.dart`, `app/test/ui/library_screen_test.dart` (+ golden).

**Produces:** `class BookImporter { BookImporter({repo, Directory booksDir, Future<ExtractedBook> Function(String path, String bookId)? extract}); Future<String> importFile(String path); }`
throws `ImportError(message)` for duplicate / image-only / unreadable; `LibraryScreen`: header with provider + quota line,
book tiles (title, "Map 3 / 16 chapters" or "12 of 40 concepts seen" progress bar in accent, pause switch), FAB "＋ Add book"
(file_picker, pdf/epub) → import → `fill()`; Settings button (placeholder page until M8).

- [ ] Tests: importer copies the file under its hash id, saves the book, rejects duplicates / image-only / broken EPUB leaving nothing stored; library lists books with status/progress; pause switch calls setPaused; golden.
- [ ] FAIL → implement → PASS; commit `feat(ui): library and book import`.

### Task 6: Background refill and wiring

**Files:** `app/lib/app/background.dart`; modify `main.dart`, `android/app/src/main/AndroidManifest.xml` if the plugin needs it. Test `app/test/app/background_test.dart`.

**Produces:** `const refillTask = 'intbook.refill'`; `Future<bool> runRefill(Future<AppServices> Function() open)` (opens services, runs one fill when a provider exists, never throws, returns true);
`@pragma('vm:entry-point') void callbackDispatcher()`; `Future<void> scheduleRefill()` (periodic 6 h, unmetered + charging, keep existing).
`main()` opens services, schedules refill, runs `runApp(IntBookApp(state))`.

- [ ] Tests: runRefill with a fake provider writes posts and returns true; with no provider returns true without calls; with a throwing provider returns true.
- [ ] FAIL → implement → PASS; full gate; PROGRESS; commit `feat(app): background refill and app wiring`.
