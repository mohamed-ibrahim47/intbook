# M8 Onboarding, Settings, Saved list and Export Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A first-run flow that gets a Gemini key in about a minute, a Settings screen (AI key, post language, history mode, theme, export/import), a Saved list, and one archive that moves a library to another phone without any key.

**Architecture:** A `KeySetup` widget (open AI Studio → paste from clipboard → zero-token check → privacy notice) is shared by onboarding and Settings. AppState gains `saveKey`, `removeKey`, `themeChoice`; `IntBookApp` reads the theme from AppState and shows `Onboarding` until setting `onboarded` = '1'. `LibraryArchive` (in `app/lib/app/`) writes/reads a zip (manifest + database snapshot + book files) with the `archive` package; import validates first, then swaps files and reopens the database.

**Tech Stack:** Flutter, sqflite, archive, file_picker (`pickFile`, `saveFile`), url_launcher, flutter_secure_storage (keys stay there).

**Spec:** `docs/design.md` §5.2 (onboarding: welcome → "How should IntBook write?" (Gemini free preselected / Claude API key / My Claude Code) → setup → "Add your first book" → language + history mode toggles; Gemini: "Get my free key" opens AI Studio's API-key page → paste from the clipboard → zero-token check (list models) → save → privacy notice "On Google's free tier, text you send may be used to improve Google's products. Your books are never sent whole, only the pages needed." with "OK, continue"), §5.1 (keys only in secure storage, never logged, never in exports), §5.8 (Settings from Library; dark by default, light swaps), §5.9 (export/import: one archive of the database + book files, keys excluded).

## Global Constraints

- Keys live only in `flutter_secure_storage`; they never enter the database, logs, the archive, or error text.
- Claude API key (M10) and Claude Code (M9) appear in onboarding and Settings as choices marked "Coming in a later version", not selectable yet.
- AI Studio key page: `https://aistudio.google.com/apikey`.
- Theme: `system`, `dark` (default), `light`; stored in setting `theme`.
- Archive: `.zip` with `manifest.json` `{"format":"intbook-library","schemaVersion":1,"exportedAt":ISO}`, `intbook.db`, `books/<file>`.
- `app/lib/core/` never imports Flutter.

## Review Focus

- **A broken or foreign zip picked for import**: rejected with a readable message; the current library is untouched. Task 4 test.
- **Export while a fill is writing**: the archive holds a consistent database (checkpointed snapshot taken inside one transaction). Task 4 test.
- **Key check offline**: "Couldn't reach Google. Check the connection and try again."; the key is not saved. Task 1 test.
- **Clipboard text with spaces, quotes or a newline around the key**: trimmed before the check. Task 1 test.
- **Onboarding left half-way (app closed)**: next start shows onboarding again; a key already saved is kept and its step shows "Key saved". Task 2 test.

---

### Task 1: Key setup and Settings

**Files:** Create `app/lib/ui/key_setup.dart` (`KeySetup({VoidCallback? onSaved})`: "Get my free key" button → `openLink(Uri.parse(aiStudioKeyUrl))`; "Paste key" reads `Clipboard.getData`; a text field; "Check and save" → `state.saveKey('gemini', text)`; shows result line; after success the privacy notice card with "OK, continue" → `onSaved`), `app/lib/ui/settings_screen.dart` (sections: AI service (Gemini selected, others "Coming in a later version"; KeySetup or "Key saved · Remove"), Posts (language English/Arabic segmented; History mode switch), Appearance (theme System/Dark/Light), Your data (Export library / Import library → Task 4 hooks)). Modify `app/lib/app/app_state.dart` (`Future<KeyResult> saveKey(String provider, String raw)`: trims spaces/quotes/newlines, validates with a provider built for that key (`services.geminiFor(key).validateKey()`), saves on success, refreshes `hasProvider`; `KeyResult {ok, message}` messages: ok "Key saved.", rejected "Google did not accept this key. Copy it again from AI Studio.", offline "Couldn't reach Google. Check the connection and try again."; `removeKey(provider)`; `ThemeChoice themeChoice` + `setTheme`), `app/lib/app/services.dart` (`GeminiProvider geminiFor(String key)`), `app/lib/main.dart` (theme from AppState), `app/lib/ui/library_screen.dart` (gear opens Settings). Tests `app/test/app/key_setup_state_test.dart`, `app/test/ui/settings_screen_test.dart` (+ golden `settings.png`).
- [ ] Tests: trimming (`'  "AIzaX"\n'` → `AIzaX`); rejected key not stored; offline (ProviderError transient) not stored with the offline message; ok stored + hasProvider; removeKey; theme persisted and applied to MaterialApp; Settings shows sections and the "Coming in a later version" choices; golden.
- [ ] FAIL → implement → PASS; gate; commit `feat: settings and key setup`.

### Task 2: Onboarding

**Files:** Create `app/lib/ui/onboarding.dart` (`Onboarding({required VoidCallback onDone})` PageView without swipe: Welcome (logo, one line, "Start") → "How should IntBook write?" (Gemini free preselected; Claude API key / My Claude Code disabled with "Coming in a later version") → KeySetup (skip allowed: "Later") → "Add your first book" (Add book → same import as Library; "Later") → Language + History mode toggles → "Start reading" sets `onboarded`=1 and calls onDone). Modify `app/lib/app/app_state.dart` (`onboarded` loaded in refresh; `finishOnboarding()`), `app/lib/main.dart` (home = Onboarding until onboarded). Tests `app/test/ui/onboarding_test.dart`.
- [ ] Tests: steps in order with Gemini preselected and the other two disabled; skipping key and book still reaches the end; Start reading sets onboarded and shows the tabs; a second launch with a saved key but not onboarded shows "Key saved" on the key step; the app opens on tabs once onboarded.
- [ ] FAIL → implement → PASS; gate; commit `feat: onboarding`.

### Task 3: Saved list

**Files:** Modify `app/lib/data/repository.dart` (`Future<List<Post>> savedPosts()`: saved = 1, any status but dropped/flagged, newest save first — add `saved_at` set by `toggleSaved`), `app/lib/app/app_state.dart` (`Future<List<FeedItem>> savedItems()`), create `app/lib/ui/saved_screen.dart` (list of PostCard / reels shown as a title card; empty text "Tap 🔖 on a post to keep it here."), `app/lib/ui/feed_screen.dart` (app-bar bookmark icon opens it). Tests `app/test/data/saved_posts_test.dart`, `app/test/ui/saved_screen_test.dart`.
- [ ] Tests: saved seen posts stay listed; unsave removes; newest save first; dropped/flagged excluded; screen shows items and the empty text; feed icon opens it.
- [ ] FAIL → implement → PASS; gate; commit `feat: saved list`.

### Task 4: Export and import

**Files:** Create `app/lib/app/library_archive.dart` (`Future<List<int>> exportArchive(AppServices s)`: inside one `db.transaction` run `PRAGMA wal_checkpoint(FULL)` (ignore if not WAL) and read the db file bytes, add every file in `booksDir`, add manifest; `Future<void> importArchive(AppServices s, List<int> bytes)`: decode and validate (format, schemaVersion ≤ 1, `intbook.db` present and opens as an IntBook DB with a `books` table) **before** touching anything, then close the db, write files (books dir replaced), reopen; book rows' `file_path` rewritten to this phone's books dir; throws `ArchiveError(message)`), modify `app/lib/data/repository.dart` (`db` replaceable via `reopen(Database)`), `app/lib/app/app_state.dart` (`exportLibrary()` → `FilePicker.saveFile(fileName: 'intbook-library-YYYY-MM-DD.zip', bytes:)`; `importLibrary()` → pick `.zip`, import, refresh; both return a message), `app/lib/ui/settings_screen.dart` (buttons + confirm dialog for import: "This replaces the library on this phone."). Tests `app/test/app/library_archive_test.dart`.
- [ ] Tests: round trip (books, posts, seen, quiz state, settings) into an empty second library; the archive bytes contain no key (a MemoryKeyStore key string never appears) and no `key` rows; foreign zip / not a zip / newer schemaVersion → ArchiveError and the target library unchanged; book file paths point at the target books dir; export during an open write transaction from another call still yields a DB that opens.
- [ ] FAIL → implement → PASS; gate; PROGRESS; commit `feat: export and import`.
