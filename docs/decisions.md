# IntBook build decisions

Every ruling made while building M3–M11 without check-ins, and every review finding deferred as minor.
Each ruling ends with what it costs if it was wrong. Copied from the per-milestone ledgers.

## M3 (m3-posts)

### Rulings

- Ruling: user said "merge to main and continue until u finish the remaining points in the plan" (2026-12-11): plans M3–M11 are written and executed without check-ins; stops only for keystore creation, publishing/pushing, and the user-only live checks — cost if wrong: none.
- Ruling: the WorkManager background job (PLAN M3 row) moves to M4, where the app shell creates the services a background isolate needs — cost if wrong: none, M4 owns it.
- Task 1: Ruling: Post/Diagram/Slide/Quiz equality compares their JSON (one source of truth for what is stored) — cost if wrong: none.
- Task 2: Ruling: conceptsWithPosts counts every non-dropped post (ready, seen, held) so a concept is never written twice; quiz posts are forced to 'held' inside savePosts — cost if wrong: none.
- Task 3: Ruling: the "retry invalid JSON once" loop is a shared helper completeParsed (engine/json_call.dart) used by the matcher and writer; MapBuilder keeps its own copy for now — cost if wrong: none.
- Task 3: Ruling: a link is kept whichever way round it comes, as long as one side is the new book (the plan's rule); the test's case was corrected to a pair with neither side in the new book — cost if wrong: none.
- Task 4: Ruling: the gate is all-or-nothing per concept (post + quiz + asked reel must all pass); a citation may only use units actually sent for that concept (a subset of its map units when the 60k budget trims them) — cost if wrong: an occasional extra retry request.
- Task 4: Ruling: a carousel with fewer than 2 slides is kept as a text post instead of failing; an adds job always becomes a text post with no reel (any reel in the answer is ignored) — cost if wrong: none.
- Task 4: Ruling: a single unit larger than a concept's share is cut to fit (the quote check still uses the full unit text) — cost if wrong: a quote from the cut tail fails, regenerated once.
- Task 4: Ruling: added Repository.bookTitle for the "seen before" line — cost if wrong: none.
- Task 5: Ruling: pause became a books.paused flag (status CHECK no longer has 'paused'), which also fixes M0–M2 deferred minor 6 — cost if wrong: none (nothing shipped).
- Task 5: Ruling: dropped concepts are remembered as settings 'dropped:<id>' and never re-planned (M7's "This is wrong" can clear them) — otherwise every fill would pay 2 requests for them again — cost if wrong: a concept with a fixable quote stays out of the feed until cleared.
- Task 5: Ruling: concepts already planned (have posts), seen or dropped count as known for prerequisites, and so do concepts linked to them; the writer chunks are per book in first-appearance order; ProviderError on one book/chunk is reported in FillResult.errors and the fill carries on — cost if wrong: none.
- Review: Ruling: I5 (reels only written alongside new feed concepts) fixed now rather than in M5 — a Reels-only reader runs dry after 5 — cost if wrong: none.

### Deferred minors

- M1 createdAt follows write order, not plan order (retry-passed concepts can follow dependents; books shown in blocks)
- M2 60k budget can be overshot by a few hundred chars
- M3 a job with no units still goes out (retry then drop)
- M4 carousel→text fallback keeps the one-line carousel body
- M5 matcher stored count includes duplicates

## M4 (m4-shell-feed-library)

### Rulings

- Ruling: m4-shell branches from m3-posts (M4 consumes FeedFiller/Post); M3 review fixes land on m3-posts and get merged into m4-shell — cost if wrong: none.
- Ruling: accent violet #8B6CFF on dark / #5B3DF5 on light (mockup accent #5b3df5 is too dark on pure black) — cost if wrong: a colour tweak.
- Task 1: Ruling: the theme uses InkRipple instead of Material 3's InkSparkle (its shader can't load in the test renderer; a plain ripple also fits the monochrome look) — cost if wrong: a slightly different tap effect.
- Task 1: Ruling: test/flutter_test_config.dart loads Roboto + Material icons from the Flutter SDK cache so goldens show real text — cost if wrong: goldens differ on another machine's SDK (local-only project).
- Task 2: Ruling: the quota line sums today's requests over all Gemini models against the sum of their free limits ("Today 2 / 520 free requests") — one number a reader understands — cost if wrong: hides that the 20/day writer can run out first (the feed's "waiting" message covers that).
- Task 2: Ruling: FeedBlock order: noProvider > noBooks (all paused counts as none) > mapping (any active book not ready) > waiting (last fill's waitingUntil still ahead) > none — cost if wrong: a less specific empty message.
- Task 3: Ruling: diagram layout = longest-path columns (relaxation capped at n rounds for cycles), a column with more nodes than fit at 40 px rows wraps into extra columns; back edges curve around — cost if wrong: dense diagrams get small boxes (labels ellipsise, never overflow).
- Task 3: Ruling: code blocks use the platform 'monospace' family; tests map it to Windows Consolas (read only from C:) — cost if wrong: goldens need regenerating on another machine.
- Task 4: Ruling: screen tests use FakeAppState (test/support) whose actions change in-memory lists and record calls — widget tests run on a fake clock where sqflite's isolate never completes — cost if wrong: AppState's DB paths are covered by app_state_test instead.
- Task 4: Ruling: added lib/ui/app_scope.dart (InheritedNotifier) — the plan named AppScope.of without a file — cost if wrong: none.
- Task 5: Ruling: file_picker 13 has no FilePicker.platform; uses the static FilePicker.pickFile — plan's call shape was for older versions — cost if wrong: none (compile-checked).
- Task 5: Ruling: the importer extracts before copying, and a failed save deletes the copy, so a refused book leaves nothing behind; an EPUB titled "Untitled" falls back to the file name — cost if wrong: one extra file read per import.
- Task 6: Ruling: runRefill logs only the error's type, never its message — a third-party error message could echo request details (the Gemini key is in a header and already scrubbed, but this is defence in depth) — cost if wrong: harder background debugging.
- Task 6: Ruling: main() runs the app before scheduling and starts one fill on launch; Reels and Map tabs are placeholders until M5/M6 — cost if wrong: a launch fill spends quota on open (it is a no-op when stock is full).
- Review: Ruling: Minor M11 (no INTERNET in release manifest) re-graded to Critical by effect (the release app could reach no AI) — fixed, "the release manifest may use the network" RED→GREEN — cost if wrong: none.
- Review: Ruling: Minor M4 (theme followed the system) re-graded to Important (design says dark by default) — fixed, "dark by default, even on a light-mode phone" RED→GREEN — cost if wrong: none.
- Review: Ruling: "markSeen removes the post" (plan Task 2 test) overruled by review C1 — test now expects the post kept and marked seen — cost if wrong: none; the plan contradicted the reading experience.
- Review: Ruling: declined "no key entry in M4" — planned for M8, no APK before then — cost if wrong: none until M8.
- Review: Ruling: declined "saved posts have nowhere to be viewed" — becomes a finding for M8: add a Saved list reachable from Library — cost if wrong: Save does nothing visible until M8.
- Review: Ruling: declined markdown-lite edge cases (a * b * c, list numbering) — AI output keeps code in backticks — cost if wrong: an occasional stray italic.

### Deferred minors

- M1 overlapping refresh() can paint stale data (generation counter)
- M2 a fill requested during a fill is dropped, not queued (new book waits for next fill)
- M3 SeenTracker: index-keyed rebuild restarts timers; very tall cards never auto-seen; tab switch/background may not cancel the timer (handled with TabActive in M5)
- M5 first frame says "No AI set up yet" before refresh; AppServices.open failure leaves the splash
- M6 import reads whole file into memory on the UI isolate; file_picker cache not cleared
- M7 file type decided by extension only (extensionless content URIs refused)
- M8 importing the same file twice at once can delete the first copy
- M9 long chains give tiny boxes; back edges can bend outside the box
- M10 progress doesn't update during long fills
- M12 schema changes in v1 onCreate; flags table has no FK/index (bump version + onUpgrade after release)

## M5 (m5-reels)

### Rulings

- Ruling: m5-reels branches from main after the M4 merge (0106249) — cost if wrong: none.
- Task 1: Ruling: progress counts reading time per scene (capped at its estimate), so a voice slower than 2.5 words/s holds the bar until speech ends, and "seen" never comes early — cost if wrong: the bar pauses briefly on slow voices.
- Task 1: Ruling: resume replays the current scene from the start of its speech (TTS can't resume mid-sentence) — cost if wrong: a repeated sentence after a pause.
- Task 1: Ruling: FlutterTtsNarrator caches isLanguageAvailable per voice and returns false on any engine error, so a phone without the Arabic voice plays silently with captions — cost if wrong: a voice installed mid-session is used only after restart.
- Task 2: Ruling: reels use the same keep-in-place merge as the feed (a reel marked seen at 50 % stays in the pager until the next start) — otherwise the PageView would jump while the reel plays — cost if wrong: watched reels linger for the session.
- Task 2: Ruling: the tab-switch test through the whole app passes even without the gate (IndexedStack reports invisibility in tests), so a direct SeenTracker test with the card still painted pins TabActive; lifecycle test checked RED with the gate off — cost if wrong: none.
- Task 3: Ruling: "animated scenes" = AnimatedSwitcher fade + scale between scene diagrams, no perpetual highlight pulse (an endless animation would also block pumpAndSettle-based tests) — cost if wrong: reels look calmer than a pulsing design.
- Task 3: Ruling: reels use the mockup's dark #11131A canvas and #FFD166 progress accent in both themes — cost if wrong: none (reels are always full-screen dark like the mockup).
- Task 3: Ruling: Got it on a reel marks it seen and pages to the next one; the reel stays in the pager (no jump) — cost if wrong: none.
- Task 3: Ruling: the narrator defaults to FlutterTtsNarrator created lazily by ReelsScreen; tests inject FakeNarrator — cost if wrong: none.
- Review: Ruling: declined iOS TTS behaviour, timer drift under jank, landscape, reel order, seen reels kept until next start, double markSeen — Android-only app for now; the rest harmless or by design — cost if wrong: small.

### Deferred minors

- M-1 swipe test doesn't assert stop-before-speak order
- M-2 no test for backgrounding on the Reels screen
- M-3 empty Reels screen says "Pull down" but has no pull-to-refresh
- M-4 status line says "phone voice" when no voice exists for the reel
- M-5 reel keeps talking behind the "This is wrong" dialog
- M-6 speech requests no audio focus (plays over music)
- M-7 whole reel rebuilds 10×/s
- M-8 pause() drops the progress bar to the scene start
- M-9 setLanguage result ignored (Arabic could be read by the English voice)

## M6 (m6-map-checks)

### Rulings

- Ruling: m6-map-checks branches from main after the M5 merge (f2f0f37) — cost if wrong: none.
- Task 1: Ruling: a check is scheduled when the concept is first seen (in markPostSeen, same transaction), so concepts seen before M6 on a dev DB get none — no installed DBs exist — cost if wrong: none.
- Task 1: Ruling: markPostSeen takes an optional `at` (AppState passes services.now()) so schedules are testable — cost if wrong: none.
- Task 2: Ruling: a check answered stays on screen (with its result) until Continue even after a refresh; due checks alone count as a non-empty feed — cost if wrong: none.
- Task 2: Ruling: right/wrong use fixed green #2EB67D / red #E5484D (the design's "one accent" governs progress and "next"; right/wrong needs a universal signal) — cost if wrong: two extra colours on quiz cards only.
- Task 3: Ruling: the graph is a grid (column = prerequisite depth, wrapped at 12 rows; rows ordered by book then first unit); pixel sizes belong to the screen — keeps core/ Flutter-free — cost if wrong: none.
- Task 3: Ruling: filtered to one book, "next" is that book's next concept (other books treated as paused) — cost if wrong: none.
- Task 4: Ruling: MapModel.build gained `pausedBooks` (paused books are drawn, never "next") — found when the golden put "next" on a paused book — cost if wrong: none.
- Task 4: Ruling: the graph opens centred on the next concept (not the left edge), re-centring only when "next" changes — beyond the plan; the golden showed next off-screen — cost if wrong: none.
- Task 4: Ruling: percent shown as "67%" (mockup style), not "67 %" — cost if wrong: none.
- Review: Ruling: I-3 fixed by option (a) (checks join at start, pull, Continue and app resume) — not (b) calendar-day due — the jump is what hurts, and (a) removes it fully; changing due semantics would also move the Leitner schedule — cost if wrong: a morning reader still meets an evening concept's check ~2 days later; switch due to local day later.
- Review: Ruling: added AppState.resumed() wired to AppLifecycleListener — without it a reader who leaves the app in the background overnight never gets the day's checks until a pull — cost if wrong: none.
- Review: Ruling: I-4's map-widget reuse (same widget instance per MapModel) and arrow repaint by edge identity are covered by the model-reuse test, not a widget test — cost if wrong: extra relayouts on feed actions, a performance-only regression.
- Review: Ruling: reviewer's "Declined to judge" items (Leitner as days-since-seen, no DB onUpgrade before first install, no flag on quiz cards, fill-isolate lock races, delete-book chip, arrows behind boxes) stand as the plan/ledger already rule; the onUpgrade one must be revisited before the first install (M11) — cost if wrong: a schema change after release would break installed DBs.

### Deferred minors

- up to 6 check cards at once (kept + 3 new); plan says at most 3.
- paused books dimmed/marked only on the chip, not on the map nodes.
- Path topics don't say which book they belong to; books ordered by sha256 id.
- "2 books" label is fixed even when linked in 3+ books.
- map centring edge cases (rotation/resize, next in a far column after filter).
- Map empty states (filtered book with no concepts yet).
- test gaps listed in review minor 7.
- light-theme contrast of the fixed quiz green #2EB67D (~2.6:1 on white).

## M7 (m7-history-language-flags)

### Rulings

- Task 1: Ruling: extractJson runs on every parsed answer (not only grounded ones) — harmless for schema-forced JSON, and one code path — cost if wrong: none.
- Task 1: Ruling: a failed (400) grounded attempt isn't counted in quota usage, matching how other failed calls are treated — cost if wrong: our count runs one under Google's on those days.
- Task 2: Ruling: WebSource lives in core/post.dart (re-exported by engine/provider.dart) — posts store links and core can't import engine — cost if wrong: none.
- Task 2: Ruling: a "newer sources say" note is kept only when the answer had web sources, and its link only if http(s) — the note claims newer sources, which a 💭 answer doesn't have — cost if wrong: a real newer fact from the model's own knowledge is not shown.
- Task 2: Ruling: history cards are written after the feed step even when the feed is full, at most 4 concepts per fill (one request), earliest taught concepts first — keeps history in step with what was read, one request per fill — cost if wrong: history trails teaching by a fill.
- Task 2: Ruling: added url_launcher (+ https VIEW <queries> entry) so 🌐 links open — the spec says "with links" — cost if wrong: one more dependency.
- Task 2: Ruling: Library gets the History mode switch now (M8 Settings/onboarding may move it) — cost if wrong: none.
- Task 3: Ruling: the whole Arabic card (actions included) is laid out RTL, not just the text — natural mirroring for an Arabic reader; code blocks stay LTR via MarkdownLite — cost if wrong: buttons sit mirrored.
- Task 3: Ruling: no Arabic golden — test fonts have no Arabic glyphs (boxes); direction is asserted by widget tests instead — cost if wrong: an Arabic layout glitch is caught only on a phone.
- Task 3: Ruling: AppState.setLanguage stores the choice only; the picker UI is M8 Settings/onboarding — cost if wrong: none.
- Task 3: Ruling: the M6 map timing test flaked under the parallel suite (171 ms vs a 100 ms limit); it now takes the best of 3 runs against 150 ms (old loop ≥ ~360 ms, new ~40 ms) — cost if wrong: a slower machine could still flake it.
- Task 4: Ruling: the rewrite keeps the old post's created_at (feed position) and AppState swaps it into the same card slot — "in the old one's place" — cost if wrong: none.
- Task 4: Ruling: history cards are not regenerated on a flag (note saved only) — the spec's regeneration is "from its pages", which history cards don't have — cost if wrong: a wrong history card stays until history is turned off.
- Task 4: Ruling: the writer still answers post + quiz (+ reel) for the concept; only the flagged kind is kept (write(save: false)) — reuses the gated writer unchanged — cost if wrong: a few extra output tokens per rewrite.
- Task 4: Ruling: posts.status CHECK now allows 'flagged' (schema edited in place; nothing installed yet) — cost if wrong: none before M11.
- Task 4: Ruling: fixed a pre-existing ordering bug found by the flag test: created_at stored with toIso8601String sorted wrong at whole milliseconds; now fixed-width (sortableTime). quiz_state.due still uses toIso8601String (µs-level error only) — cost if wrong: a check due within the same millisecond shows a moment late.
- Task 4: Ruling: Regenerator never throws (any failure → old post kept, "Your note is saved.") — a UI action must not crash — cost if wrong: a programming error shows as a polite message instead of a crash in debug.
- Review: Ruling: I-1 attribution: a card gets the sources of grounding supports whose text overlaps its own (6-word window, normalised); a single-card answer keeps all its sources; cards with no matching support are 💭 — cost if wrong: a grounded card whose supports quote JSON-escaped text oddly shows as 💭.
- Review: Ruling: I-5: any per-day 429 on a grounded call retries once without search (no markExhausted); a real model limit is caught on the ungrounded retry — cost if wrong: one extra request on days the model's own limit is hit by a history call.
- Review: Ruling: reviewer's declined items stand: rewrite vs background fill doesn't take the FillLease (one short transaction; same quota race as before); quick checks have no "This is wrong" button (spec lists text posts and reels); free-tier grounding availability awaits the user's live check; Google's grounding display terms (redirect URLs, M-8) to check before release — cost if wrong: grounding links may need Google's "search suggestions" chip shown to comply.

### Deferred minors

- M-1 seeing a history card counts its concept as seen and schedules its quick check.
- M-2 with two books, history comes from the first book (by id) for a long time.
- M-3 a rewrite uses today's language setting, not the post's language.
- M-4 rewriting an "adds" post may use a twin the reader never saw.
- M-5 "Rewriting from the book…" shown for history cards, which are never rewritten.
- M-6 link opening has no guard (bad URL throws) or feedback.
- M-7 newer.url is whatever URL the model wrote (not checked against sources).
- M-8 grounding links are Google redirect URLs (may expire; display terms).
- M-9 extractJson breaks on a brace in prose before/after the JSON.
- M-10 golden-failure images committed (app/test/ui/failures/library_*.png) — remove + git-ignore before M11.
- M-11 small RTL leftovers (quiz Continue alignment, etc.).

## M8 (m8-onboarding-settings-export)

### Rulings

- Task 1: Ruling: AppServices gained `httpClient` (used by geminiFor/provider) so the key check can be tested with a mock — cost if wrong: none.
- Task 1: Ruling: a non-transient check failure other than 400/401/403 says "Google could not check the key right now. Try again in a minute." and saves nothing — cost if wrong: a valid key is re-entered later.
- Task 1: Ruling: the key field is shown in plain text (not obscured) so the reader can see a paste worked; it is never logged — cost if wrong: shoulder-surfing during setup.
- Task 1: Ruling: the History mode switch stays in Library too (design §5.8 lists it there) and is also in Settings — cost if wrong: none.
- Task 2: Ruling: "offers to paste on return" is a visible Paste key button, not an automatic clipboard read on resume — Android 12+ shows a clipboard-access toast and reading unasked feels intrusive — cost if wrong: one extra tap.
- Task 2: Ruling: AppState.onboarded is null until the first refresh and the app shows a blank frame then, so onboarding never flashes for a finished reader — cost if wrong: a blank frame for the first DB read.
- Task 2: Ruling: addBookFlow became public with a `snackbars` switch; onboarding shows progress/errors in place (snackbars covered the step buttons) — cost if wrong: none.
- Task 3: Ruling: saved reels show as a title card with their captions (playing happens in the Reels tab) — a full reel player in a list would autoplay and cost memory — cost if wrong: no in-place playback from Saved.
- Task 3: Ruling: saved posts of paused books stay in Saved — a bookmark is the reader's own — cost if wrong: none.
- Task 3: Ruling: untracked and git-ignored app/test/ui/failures (M7 minor M-10), done now because every golden change rewrote those tracked files — cost if wrong: none.
- Task 4: Ruling: the archive holds data.json (every table's rows, read in one transaction) instead of the intbook.db file — minSdk 24 phones ship SQLite 3.9 (no VACUUM INTO), a file copy can't snapshot safely while a fill writes, and import then needs no DB reopen — cost if wrong: a larger archive than a binary DB copy.
- Task 4: Ruling: settings are replaced by the archive's (language, history, theme, onboarded…), except the phone-only fill_lock — "replaces the library" — cost if wrong: the new phone takes the old phone's theme.
- Task 4: Ruling: import doesn't take the FillLease; a fill running during import may fail its writes (caught, retried next fill) — cost if wrong: one failed fill line right after an import.
- Task 4: Ruling: book files the imported library doesn't use are deleted from the books folder after a successful import — cost if wrong: none (they belong to the replaced library).
- Review: Ruling: declined-to-judge items (usage table travels in the archive; theme carried over; onUpgrade tracked for M11; goldens; failures/ untracking; file_picker Android code) stand as they are — each is cosmetic, already tracked, or unrunnable before the APK — cost if wrong: a quota line off for one day after an import.

### Deferred minors

- M-1 import wipes a live fill_lock row
- M-2 same-named book file overwritten, not restored on rollback
- M-3 kill mid-import leaves orphan book files
- M-4 no size cap on archive entries (zip bomb)
- M-5 a throwing first refresh leaves a blank screen
- M-6 replacePost doesn't copy saved_at
- M-7 Saved screen reloads the map on every notify
- M-8 whole MaterialApp rebuilds on every notify
- M-9 key Remove has no confirmation
- M-10 secure-storage write error leaves "Checking…"
- M-11 archive schemaVersion not tied to DB version
- M-12 export-during-fill test uses one DB connection

## M9 (m9-claude-code-mode)

### Rulings

- Task 0: Ruling: M9 runs in worktree D:/dev/tmp/intbook-m9 (branch m9-claude-code from c6a0587) while the M8 reviewer reads the main checkout; it is re-based onto main after M8 merges — cost if wrong: one merge of M8 fixes into this branch.
- Task 1: Ruling: the template is bundled as one asset, assets/library_template.json (path → text), not as an asset folder — Flutter asset folders don't reliably carry dot-folders like .claude — cost if wrong: none (one file).
- Task 1: Ruling: the app also pushes books/<id>/book.json (title + chapter unit ranges) and progress.json gains "written" (concepts that already have posts) — map.json needs chapter titles, and a claude/... branch can't see packs on other branches — cost if wrong: two small extra fields Task 3 must write.
- Task 1: Ruling: the skill builds concept ids with the app's conceptKey rule and does no cross-book matching in v1 (map.json has no link field) — cost if wrong: a concept taught by two books gets two posts in Claude Code mode.
- Task 2: Ruling: branches() became branchHeads() (name → head commit) and tree() takes a commit sha — a branch name with a slash (claude/...) in a URL path is not reliably resolved, and heads let sync skip unchanged branches — cost if wrong: one extra call per changed branch.
- Task 2: Ruling: device-flow polling also stops on its own once expires_in has passed, and a 403/429 reads "GitHub is limiting requests right now" — GitHub can keep answering pending — cost if wrong: none.
- Task 2: Ruling: only the first 100 branches are read — a library repo with >100 branches is unlikely — cost if wrong: packs on branch 101+ are not seen.
- Task 3: Ruling: LibrarySync takes the remote as a GitHubRepo (tests subclass it) rather than a new interface — one implementation exists — cost if wrong: a small refactor if a second remote appears.
- Task 3: Ruling: push skips the commit when no new book and the state files are byte-identical to the last push (kept in setting cc:state) — avoids an empty commit on every fill — cost if wrong: none.
- Task 3: Ruling: a passing post replaces a live flagged post of the same concept and kind via replacePost, and clears that concept's rejected entries; flags.json lists only flags on live posts — mirrors the in-app rewrite — cost if wrong: an old flagged post stays if Claude writes a different kind.
- Task 3: Ruling: posts whose concept or book isn't on the phone are rejected with reason "concept"; SyncResult counts maps separately from posts — cost if wrong: none.
- Task 4: Ruling: the client id lives on AppServices (githubClientId, default the const from github_config.dart) so tests can enable the choice; the const stays empty until the user registers the OAuth App — cost if wrong: none.
- Task 4: Ruling: sign-in commits the whole template every time setup runs (also refreshes engine/ in an existing repo); setup runs once per sign-in — cost if wrong: one extra commit on re-sign-in.
- Task 4: Ruling: "Use Gemini" is tapping Gemini in Settings; the GitHub token stays stored for switching back — cost if wrong: a stored token the reader thinks is gone (Remove for GitHub is not built).
- Task 4: Ruling: onboarding's Claude Code choice opens the same setup page and then jumps to "Add your first book" (skips the Gemini key step) — cost if wrong: none.
- Task 4: Ruling: hhmm() moved from feed_screen.dart to app_state.dart so the sync status line can use it without app/ importing ui/ — cost if wrong: none.
- Review: Ruling: declined-to-judge items (repo scope, background job not syncing in Claude Code mode, 100 MB file limit, non-Latin concept keys, OAuth App registration, cross-book duplicates) stand — each is mandated by the plan/spec, a user release step, or an accepted ruling — cost if wrong: duplicates across books in Claude Code mode.

### Deferred minors

- 1 push loses a race with Claude Code pushing to the default branch (422, no retry; pull skipped)
- 2 no retry when the ref isn't ready right after repo creation
- 3 skill doesn't say git pull first / pull --rebase before push (PC case)
- 4 non-GitHubError failures don't update ccStatus; every 403 reads as rate limiting
- 5 "concept" rejections go to flags.json and never clear
- 6 imported citations aren't limited to the concept's units
- 7 device-flow wait can't be cancelled; a late approval switches mode silently
- 8 misplaced doc comment above hhmm; sync imports among app imports
- 9 Library card lacks Open Claude Code / copy command; no separate "Creating your library…" step
- 10 per-call http.Client instances never closed

## M10 (m10-claude-api-key)

### Rulings

- Task 0: Ruling: M10 starts in worktree D:/dev/tmp/intbook-m10 on branch m10-claude-api cut from m9-claude-code (M9 under review); M9 fixes get merged in before M10 merges — cost if wrong: one merge.
- Task 1: Ruling: the picked model writes every task (map pass at effort low, posts at medium), not a cheaper model for the map — the spec has one model picker with a cost per book — cost if wrong: Opus readers pay Opus prices for the map pass too (shown in the estimate).
- Task 1: Ruling: the JSON schema goes into the system prompt and the answer is cut out with extractJson, instead of structured outputs — our schemas aren't written for strict mode, and grounded Gemini already works this way — cost if wrong: an occasional unparseable answer, caught by the existing parse-failure path.
- Task 1: Ruling: anthropic-version 2023-06-01; usage is kept per UTC month under provider "claude" — cost if wrong: none.
- Task 2: Ruling: "≈ $X per book before adding a book" is shown on the book's Library row from the moment it is imported (and on the model picker per 300 pages), not as a dialog before import — the page count is only known after extraction, and mapping can be paused from that row — cost if wrong: the reader sees the price a moment after adding, not before.
- Task 2: Ruling: the estimate assumes ≈500 tokens per unit, input 2.2× the text, ≈1300 output tokens per 2.5 units (documented in core/cost.dart) — cost if wrong: estimates off by tens of percent; labelled "≈".
- Task 2: Ruling: the Library widget test sets hasProvider by hand; the real key wiring is Task 3 — cost if wrong: none.
- Task 3: Ruling: "fill uses ClaudeProvider (MockClient hit api.anthropic.com)" is checked as services.provider() returning a ClaudeProvider with the stored model/web-search plus the key check hitting api.anthropic.com — the provider's own requests are Task 1's tests; a full fill needs a mapped book and prompts — cost if wrong: a wiring gap between filler and provider would slip (filler takes any AiProvider).
- Task 3: Ruling: picking a service is chooseProvider(name), which only switches the `provider` setting; each service keeps its own key, so with no key the Settings card shows that service's setup — cost if wrong: a reader who taps Claude by mistake sees "No AI key yet" until they tap Gemini again.
- Task 3: Ruling: Claude privacy notice says "Anthropic does not train its models on API data by default. Your books are never sent whole, only the pages needed." (design gives no text; mirrors the Gemini notice) — cost if wrong: copy to adjust if Anthropic's terms change.
- Task 3: Ruling: web search choice is offered at key setup and as a switch in the saved Claude card (setting claude_web_search) — cost if wrong: none.
- Review: Ruling: declined-to-judge items (cost after import not before — Task 2 ruling; picked model also maps; schema in prompt not structured outputs; privacy wording; web-search result block shape; new-account rate tiers; Batches API; merge b526c2b) stand — each is a recorded ruling, a deliberate simplicity choice, or outside M10 — cost if wrong: Opus readers pay Opus prices for the map pass too.

### Deferred minors

- M1 pause_turn (web search) not continued; reads as a parse failure
- M2 usage after a server-side fallback is recorded under the fallback model and left out of the spent line if that model isn't in models.json
- M3 web-search request charges ($10/1000) not in the spent line
- M4 a retry-after above the 60 s cap is cut and retried too early
- M5 the per-book estimate runs above design's own figures (≈$2.22 Sonnet per 300 pages)
- M6 errorText names the current provider, not the one whose fill failed (after a switch)
- M7 a long error line can be cut at 140 chars (the billing case now has its own full line)
- M8 the book cost line ignores chapters already mapped/written

## M11 (m11-release)

### Rulings

- Task 0: Ruling: Tasks 2 and 3 start while the M10 review runs, on m11-release cut from main before M10 merges — they touch no M10 file; main (with M10) is merged in before Tasks 1/4 — cost if wrong: a merge conflict to resolve.
- Task 1: Ruling: Gemini history cards no longer use Google Search grounding — Google's terms (aistudio.google.com/docs/terms, Grounding with Google Search, eff. 2026-03-23) allow grounded results only displayed with their Search Suggestions, forbid caching them, and allow storing suggestions only as the law requires; IntBook stores cards and shows them later — cost if wrong: Gemini readers lose 🌐 web links on history cards (Claude API opt-in search and Claude Code keep them).
- Task 1: Ruling: removed the grounding-only tests (google_search body, grounding sources/spans, refused-tool retry, grounded per-day 429) along with the dead code — they test behaviour that no longer exists — cost if wrong: none.
- Task 3: Ruling: added a pixel test (transparent corners, letters inside the 66 dp safe circle) after viewing the foreground showed nothing readable on a white preview; written after the render, so it was not seen failing — the brief named only the size test — cost if wrong: none (checked by reasoning that a full-size render fails it).
- Task 3: Ruling: the adaptive icon also declares the foreground as its monochrome layer (Android 13 themed icons) — cost if wrong: none.
- Task 4: Ruling: README screenshots are the widget-test goldens (the test font draws 📖/🌐 as boxes; the history card is left out for that reason) until the user's phone test gives real screenshots — cost if wrong: small boxes beside source labels in the README images.
- Task 4: Ruling: LICENSE copied verbatim from a pub-cache package's canonical Apache-2.0 text (appendix boilerplate left as-is); copyright line in the README — cost if wrong: none.
- Task 5: Ruling: kept Flutter's release defaults (R8 code + resource shrinking) instead of the plan's isMinifyEnabled = false — Flutter's plugin turns on shrinkResources, which fails the configure without minify — cost if wrong: a plugin missing keep rules could crash only in release; the phone test of the signed APK catches it.
- Task 5: Ruling: the check ran `flutter build apk --config-only` (generates the Gradle wrapper, builds nothing) and `gradlew :app:signingReport` (online, cache in D:\dev\gradle-home): release falls back to the debug key with no keystore — cost if wrong: none.
- Task 5: Ruling: keystore.properties' storeFile is relative to D:\claude-apps\intbook-keys — cost if wrong: the user's properties file must use a bare file name.
- Review: Ruling: I-2 README promised My Claude Code while the release shows "Needs setup at release" — fixed in the README only (section marked "coming soon"); docs change, no test — cost if wrong: none.
- Review: Ruling: declined-to-judge items (R8 shrinking on, the legal reading of Google's grounding terms, golden screenshots in the README, LICENSE text vs apache.org, icons on a real launcher, full suite not re-run by the reviewer) stand — each is a recorded ruling, checked here (suite 483/483), or settled by the user's phone test — cost if wrong: a release-only crash from shrinking, caught on the phone.

### Deferred minors

- a refused downgrade or failed migration freezes on the launch screen (thrown before runApp; message only in logcat)
- the history prompt still says "Use web search" to Gemini, which has no search tool
- stale Gemini-grounding mentions in design.md (lines 20/100/265), PLAN.md:19, a claude_provider.dart:69 comment, and the test file name gemini_grounding_test.dart
- a keystore.properties missing a key fails late with an "intbook-keys/null" path
- the legacy (Android 7) icon fills the whole 48 dp canvas and looks slightly large
