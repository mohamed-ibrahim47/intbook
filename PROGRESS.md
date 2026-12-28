# IntBook progress

## Status

- 2026-12-10: design approved (`docs/design.md`), roadmap `PLAN.md`, M0–M2 task plan
  `docs/superpowers/plans/2026-12-10-m0-m2-foundation.md`.
- 2026-12-10: **M0–M2 built** on branch `m0-m2-foundation` (Tasks 1–15, 104 tests, analyze clean): PDF + EPUB
  import with printed page numbers and chapters, quote check, concept map + feed-pack map file, next-concept
  ordering, SQLite storage, Gemini provider with quota planner (Pacific-midnight reset), map-pass prompt and
  resumable map builder. **Waiting on:** the user's two live runs with their Gemini key
  (`tool/gemini_live_check.dart`, `tool/map_live_check.dart`), then the final review and merge to `main`.
- 2026-12-11: M0–M2 merged to `main` after the final review (1 Critical + 3 Important fixed, 11 Minor deferred:
  see "Deferred minors" below). User: "merge to main and continue until u finish the remaining points in the plan".
- 2026-12-11: **M3 built** (`docs/superpowers/plans/2026-12-11-m3-posts.md`, branch `m3-posts`): post model +
  feed-pack posts file, posts/seen/links storage, write-posts and match-books prompts, cross-book matcher,
  post writer with the quote-check gate (retry once, then drop), feed filler (maps first, ~20 posts + 5 reels
  ahead, quota pause). The WorkManager background job moved to M4 (needs the app's services).
- 2026-12-11: M3 merged to `main` after the final review (Important findings fixed, 5 Minor deferred).
- 2026-12-11: **M4 built** (`docs/superpowers/plans/2026-12-11-m4-shell-feed-library.md`, branch `m4-shell`):
  theme + E3 logo, four-tab shell (Reels and Map are placeholders until M5/M6), app services + key store
  (secure storage) + AppState, markdown-lite and diagram view, Feed screen (text/carousel cards, seen after
  3 s at ≥60% or "Got it", save, "This is wrong" note, empty states), Library screen (pause switch, progress,
  quota line, Add book via the file picker) with the book importer (SHA-256 id, copy into app docs, clear
  refusals), WorkManager refill every 6 h on unmetered network while charging. Goldens in `test/ui/goldens/`.
- 2026-12-11: M4 merged to `main` after the final review (2 Critical + 5 Important fixed, plus two Minors
  re-graded and fixed: INTERNET permission in the release manifest, dark theme by default; 10 Minor deferred).
  Seen posts now stay on screen until "Got it" or a pull; one fill at a time across the app and the background
  job (a `fill_lock` lease in settings). M5 (Reels) started: `docs/superpowers/plans/2026-12-11-m5-reels.md`.
- 2026-12-11: **M5 built** (branch `m5-reels`): Reels tab — vertical pager of full-screen reels, animated
  diagram scenes with captions, read aloud by the phone's TTS (`en-US` / `ar`, silent on caption timing when a
  voice is missing), mute toggle (remembered), seen at 50 % by reading time, Got it / Save / This is wrong.
  Only the reel on screen, in the open tab, with the app in front, plays (`TabActive` + lifecycle); the feed's
  3 s seen-timer obeys the same rule.
- 2026-12-12: M5 merged to `main` after the final review (3 Important fixed: no late speech after a stop, a
  speech time limit so a TTS error can't freeze a reel, pause/resume instead of restarting at 0:00; 9 Minor
  deferred). M6 (Map + quick checks) next: `docs/superpowers/plans/2026-12-11-m6-map-checks.md`.
- 2026-12-12: **M6 built** (branch `m6-map-checks`): Leitner quick checks (1, 3, 7, 14 days; first check a day
  after a concept is first seen; wrong → box 0; passed = answered right once) shown above the feed with
  right/wrong + explanation until Continue; Map tab with Graph (zoom/pan, opens on the next concept, book
  chips, paused books dimmed and never "next", "2 books" marker) and Learning path (chapter topics, %, next).
- 2026-12-12: M6 merged to `main` after the final review (4 Important fixed: one answer per check, map "next"
  skips dropped concepts and still-mapping books, new checks join only at start/pull/Continue/app resume,
  map rebuilt only when it changes with an O(V+E) layout; 8 Minor deferred). M7 next:
  `docs/superpowers/plans/2026-12-12-m7-history-language-flags.md`.
- 2026-12-12: **M7 built** (branch `m7-history-language`): history mode (Library switch; up to 3 history cards
  for concepts already taught, Gemini Search grounding → 🌐 links, fallback to 💭 general knowledge when the
  tool is refused; "Newer sources say" box only when there were web sources); post language English/Arabic
  (a `LANGUAGE:` line in both writer prompts; Arabic cards RTL, code LTR; new posts only; picker comes in M8);
  "⚠ This is wrong" rewrites the post from its pages with the note (strict prompt), the rewrite takes the old
  card's place and the old one is kept as `flagged`; a failed rewrite keeps the old post. Also fixed: post
  times stored fixed-width so feed order holds at whole milliseconds.
- 2026-12-12: M7 merged to `main` after the final review (5 Important fixed: per-card 🌐 sources from grounding
  supports, history concepts given up after 3 misses, one rewrite per post at a time, bookmark moves to the
  rewrite, a grounded per-day 429 no longer uses up the writer model; 11 Minor deferred). M8 next:
  `docs/superpowers/plans/2026-12-12-m8-onboarding-settings-export.md`.
- 2026-12-12: **M8 built** (branch `m8-onboarding-settings`): first-run onboarding (welcome → AI choice with
  Gemini preselected, Claude options "Coming in a later version" → key: open AI Studio, Paste key, zero-token
  check, privacy notice → first book → language + history mode → Start reading); Settings from Library (key
  saved/remove, language, history mode, theme System/Dark/Light, export/import); Saved list from the feed's
  bookmark icon; export/import as one zip (manifest + every table's rows as JSON + book files, never keys;
  everything checked before anything changes).
- 2026-12-12: **M9 built** (branch `m9-claude-code`): Claude Code mode. `library-template/` (repo
  `CLAUDE.md`, `/intbook` skill with `next` and `map`, engine copy, empty `books/ feed/ state/`) bundled as
  `assets/library_template.json` by `tool/sync_engine.dart`; `engine/schemas/feed_pack.json`. GitHub
  device-flow sign-in (`lib/sync/github.dart`, token only in the key store), private `intbook-library`
  created from the template; sync pushes `books/<id>/book.json` + `pages.jsonl` (never the PDF/EPUB) and
  `state/{progress,settings,flags}.json`, pulls `books/<id>/map.json` + `feed/*.json` from `main` and every
  `claude/*` branch, each file once, every post quote-checked (failures go back in `flags.json`).
  **User step before release:** register a GitHub OAuth App (device flow enabled) and put its public
  client id in `app/lib/sync/github_config.dart`; until then "My Claude Code" shows "Needs setup at release".
  Not yet run against real GitHub or a real Claude Code session (needs the client id).
- 2026-12-12: **M10 built** (branch `m10-claude-api`): Claude API key. `lib/engine/claude_provider.dart`
  (Messages API, schema in the system prompt, effort low for the cheap tier and medium for the writer,
  server-side refusal fallback except on Haiku, web search for history cards only when the reader turns it
  on, retries on 429/529/5xx, usage recorded per model and month); `engine/models.json` lists Haiku 5.5,
  Sonnet 5.5 and Opus 5.5 with prices. Key setup: Console link, "billed separately" line, model picker
  with ≈ cost per 300-page book and no default, web-search switch; Settings and onboarding can pick it,
  Settings shows the model with Change model. Library shows "≈ $X spent this month" and, for books still
  being read, "≈ $X to read with <model>" (`lib/core/cost.dart`). Not yet run against the live API.
- 2026-12-13: **M11 built** (branch `m11-release`): Gemini history cards without Search grounding (Google's
  terms forbid storing grounded results); DB migrations (`intbookMigrations`, foreign keys switched on only
  after the upgrade); launcher + adaptive icons rendered from the logo (`flutter test
  tool/render_icons_test.dart`); README, Apache-2.0 LICENSE, `docs/screenshots/` (from goldens, to replace
  with phone shots); release signing from `D:\claude-apps\intbook-keys\keystore.properties` (bare
  `storeFile` name), debug key when absent. Every ruling and deferred minor M3–M11: `docs/decisions.md`.
  **Waiting on the user:** see the next entry.
- 2026-12-13: **Release keystore created** (`D:\claude-apps\intbook-keys\intbook.jks`, PKCS12, alias
  `intbook`, RSA 4096; cert SHA-256 `bf3680de…0cbe4a`) and the first signed APK built: 1.0.0 (code 1),
  74.2 MB, arm64/armv7/x86_64, minSdk 24, at `app/build/app/outputs/flutter-apk/app-release.apk`.
  **Waiting on the user:** phone test; Gemini live checks; GitHub OAuth App
  client id (My Claude Code is "coming soon" until then).
- 2026-12-14: **Public on GitHub** (`main`, v1.0.0 kept a pre-release with the APK; showcase + privacy
  page on `gh-pages`, https://mohamed-ibrahim47.github.io/intbook/). **Accent switched to teal**
  (`#2DD4BF` dark with dark button text, `#0E9384` light; crimson tried and dropped); errors stay red.
  Goldens, README shots and the site re-rendered; the site is now light with a dark-and-light section.
  The release APK was rebuilt with teal and replaced on v1.0.0. **Waiting on the user:** phone test,
  Gemini live checks, OAuth client id, real phone screenshots.
- 2026-12-24: **First phone test, two complaints fixed** (1.1.0, code 2). (1) No retry: Gemini timeouts and dropped
  connections are now retried, an overloaded or used-up writer model falls back to the cheap one within the
  request, and `AppState` plans its own next fill (`retryDelays`, quota reset, app reopened). (2) The feed ran
  dry: only app start and a pull refilled it, and a concept got one post for life. Now reading or nearing the
  end refills (`_topUp`, `nearEnd`), and `lib/engine/more_writer.dart` + `engine/prompts/write_more.md` write up to 9
  quote-checked follow-ups per concept (rounds done in settings `more:<conceptId>`). New posts appear during
  a fill; the feed and reels end with a status line. **Waiting on the user:** phone test of 1.1.0 (the
  follow-up prompt has only run against a fake AI, not live Gemini).
- 2026-12-25: **Second phone test** (1.2.0, code 3). (1) Posts waited for the whole map (a slide deck with 337
  one-page "chapters"): `FeedFiller` now maps and writes in turns, and `MapBuilder` groups tiny chapters.
  (2) Robotic voice: `natural_voice.dart` (download), `speech_maker.dart` (sherpa-onnx isolate), `ReelNarrator`;
  Settings > Reel voice, and an offer on the reels. `tool/voice_check.dart` runs the real model on the PC. Release
  APKs now contain arm64 libraries only. **Waiting on the user:** phone test (voice speed on a real phone is
  unmeasured; early posts have only run against a fake AI).
- 2026-12-25: **Third phone test: "it all stays still, like pictures"** (1.2.1, code 4). 1.2.0 showed 234 / 337 and no
  post. Found: a timeout has no HTTP status, so it never fell back to the cheap model (3 x 90 s, then the next
  batch the same), and no screen said what a fill was doing. Which request was slow on the phone is not known (no
  log). Now: one 90 s wait, then the cheap model for the rest of that fill (`GeminiProvider._writerDown`), thinking
  level "low" for the writer; the first two lessons are one-concept requests to the cheap model
  (`starterWrites`); a transient write failure ends that round of writing; a bad reel no longer loses its
  lesson. `FillStage` -> `FillStatus` (step, clock, last failure) on Feed, Reels and Library, and
  `AppState.comingUp` lists ideas from the map with no AI request. **Waiting on the user:** phone test.
- M11 review deferred minors: a refused downgrade/failed migration freezes on the launch screen; the
  history prompt still says "Use web search" to Gemini; stale grounding mentions in design/PLAN/a comment/a
  test file name; a keystore.properties missing a key fails late; the Android 7 icon looks slightly large.
- M10 review deferred minors: `pause_turn` with web search isn't continued; usage after a server-side
  fallback or for web-search requests isn't in the spent line; a long `retry-after` is capped at 60 s; the
  per-book estimate runs high; the error line names the current provider after a switch; long error lines
  are cut at 140 chars; the book cost line ignores progress.
- M9 review deferred minors: a push racing Claude Code's push to the default branch fails that sync
  (422, no retry); no retry if the ref isn't ready right after repo creation; the skill doesn't say
  `git pull` first on a PC; non-GitHub errors don't update the sync line, and every 403 reads as rate
  limiting; "concept" rejections never clear; imported citations aren't limited to the concept's units;
  the device-flow wait can't be cancelled; a doc comment in app_state.dart sits above `hhmm`; the Library
  card has no Open Claude Code button; HTTP clients made per call are never closed.
- **Known limit (M8 review I-1):** export/import hold the whole archive in memory (zipping runs on a
  background isolate with a progress dialog, so the screen keeps drawing). A library of several 30 MB
  PDFs could run out of memory on a small phone; streaming to a temp file is the fix if that shows up.
- M8 review deferred minors: import wipes a live `fill_lock` (UI fill and background job could overlap
  once); a same-named book file is overwritten and not restored on rollback; a kill mid-import leaves
  orphan files; no size cap on archive entries; a throwing first refresh leaves a blank screen;
  `replacePost` doesn't copy `saved_at`; Saved reloads on every notify; the whole MaterialApp rebuilds
  on every notify; key Remove has no confirm; a secure-storage write error leaves "Checking…"; archive
  schemaVersion isn't tied to the DB version; the export-during-fill test uses one connection.
- **DB upgrades (M11):** `intbookDbVersion` is 1 at release. To change the schema: bump it, add the step
  to `intbookMigrations` in `app/lib/data/database.dart` under the new number, and update `onCreate`.
  A library from a newer app is refused, never wiped.
- 2026-12-27: **A feed like social media** (test build 1.3.0, code 5). The user asked to see suggestions first and picked "C mix"
  from three mockups: `docs/superpowers/specs/2026-12-27-social-feed-design.md`, plan
  `docs/superpowers/plans/2026-12-27-social-feed.md`. Topic circles on top (`core/topics.dart`: chapters, or the whole
  book when it averages under 2 ideas a chapter); posts, checks, reels and progress strips mixed by `ui/feed_mix.dart`,
  which never moves what was drawn; posts signed by the book, long text behind "more", titles on coloured cards,
  double tap = Got it; one thread per idea; **Ask** (`engine/asker.dart`, prompt `ask_book`, one cheap request, shown
  only with a quote found in the book; hidden in Claude Code mode and without a key); Share. Got it now keeps the post
  and can be taken back; checks have no Continue. The writer prompts ask for hook titles and allow one diagram on a
  text post, so only posts written from now on have them. Also fixed: a post taller than the screen never counted as
  read. The user tried it on the phone: "its good now". **Not confirmed yet:** Ask and the new prompts with real Gemini.
- 2026-12-27: **Everything is release 1.0** (user's decision: it is still being tested). The version stays `1.0.0`; only
  the build number goes up (now 6), because Android refuses an update with a lower one. The names 1.1.0, 1.2.x and 1.3.0
  above were test builds and were never published. Same day: circles called "img_01" (chapter names stored in the
  file) now carry the main idea of that part of the book: `core/chapter_names.dart`, also for the learning path, EPUB
  page labels and book names; works on books already added. Checked on 2,903 chapter names of the user's 40 books: no
  false alarms.
- 2026-12-27: **No endless loading** (build 7). The user: "the user should see loading for ever!! it makes him nervous".
  The line under the feed's title ran for the whole fill (the whole map plus the stock: many minutes), and a pull's
  spinner waited for the same fill, while a pull during a fill changed nothing on screen. Now the line is gone,
  `AppState.pull` waits only for the reload (and for a Claude Code sync), and `FillStatus(calm: true)` in Library has no
  spinner or clock while there are unread posts. The empty feed keeps its live card. The user on the phone: "its good
  now, commit, push and update the release": build 7 replaced the APK on v1.0.0 (the tag stays where it was; the
  release notes name the commit). **Not confirmed yet:** Ask with real Gemini.
- 2026-12-27: **Website updated for build 7** (`gh-pages`, at the user's request): home page (feed, threads and Ask, natural
  voice, 56 MB, 64-bit, new pictures) and privacy policy (questions, notes on wrong posts, Hugging Face, the phone's
  speech engine, Share). When the app sends something new anywhere, the policy changes in the same release.
- 2026-12-27: **Book pages and figures (build 8; tested together with build 9).** The user asked "the app
  doesnt use images from books?"; design in `docs/design.md` §5.4. `core/figure_match.dart` (which figure),
  `import/figure_finder.dart` (where it is on the page), `import/figure_cutter.dart` (PDFium and EPUB),
  `app/book_figures.dart` (found once, kept), `ui/book_figure.dart`, `ui/book_page_screen.dart`.
  `flutter test tool/figures_check.dart` draws a sheet of cut figures per book into `tool/out/figures`. Checked on
  12 sampled pages of each of the user's 35 PDFs: 6 have no "Figure 1-2" captions and show none; in most of the other 29
  nearly every figure comes out whole (about 0.2 s each on the PC); the weak ones are Fundamentals of Database Systems
  (4 of 15) and UNIX Network Programming (7 of 17 and 3 of 15, Vol. 2 is a scan). Code listings and scanned pages are left
  out on purpose. A line of text right above a figure can slip in now and then.
- 2026-12-28: **Every picture of the book is a post (build 9; the public release is still build 7).** Build 8 still hid most pictures. The user picked "every picture is a post" + "guess the
  picture" + "picture in a reel", mixed with the lessons. Design: `docs/design.md` §5.4 and
  `docs/superpowers/specs/2026-12-28-picture-posts-design.md`. `import/table_finder.dart` (tables and code on a page),
  `core/picture_posts.dart` (which form, question, title), `app/picture_maker.dart` (makes up to 15 ahead, notes what it
  tried in `figure:fig:…`), `ui/picture_card.dart`, `SlotKind.picture` in `ui/feed_mix.dart`. On samples of the user's PDFs
  the cutter gave 300 of 348 figures, 164 of 225 tables and 36 of 124 code examples; the rest are left out. EPUBs give
  figures only.
- 2026-12-29: **Build 9 on the phone.** With a slide course the feed looked the same as before; with another book the
  pictures came. Likely reason: slides carry no "Figure 1-2" captions, and captions are all the app looks for (that PDF
  is only on the phone, so its pages have not been seen). Open: (1) for a book of slides, use the slide itself as the
  picture, once a page of it has been looked at; (2) the Library should say how many pictures a book has, so "none" doesn't
  look like a broken update.
- 2026-12-29: **Build 10** = build 9 plus one fix from a security review: a book's id in an imported library became part of
  an image's file name unchecked (`library_archive.dart` now refuses such ids, `book_figures.dart` cleans the name).
  The user checked it on the phone.
- 2026-12-29: **Build 10 is public** (`v1.0.0` replaced in place, built from 815d9e9; notes updated) and the home page shows
  the pictures (`gh-pages` 17b8496, 738 tests, 57 MB). Its two new screenshots use a made-up book, "Streaming Notes (demo)",
  because they show quotes. The privacy page still says "build 7"; what it says still holds, since pictures send nothing.

## Decisions made while building

- Chapters come from outline entries that look like chapters (`Chapter 5`, `5. Title`, `Appendix A`), not
  from outline depth; pages before the first chapter are "Front matter".
- Printed page numbers are read from the running footer/header; if under half the pages have one, the whole
  book uses file page numbers (never a mix). Gaps are filled from a numbered neighbour within 3 pages.
- EPUB units are h1–h3 sections; the chapter's own title heading starts no section.
- Concepts merge within a book by `conceptKey` (lowercase, last word singular); prerequisites resolve by key in
  the same book only, unknown ones drop. Cross-book links are M6's job.
- Feed order: ready concepts first (all prerequisites seen), books alternate, earliest page first; cycles
  can't block (blocked concepts fill in by fewest unseen prerequisites).
- Quota: a day runs midnight to midnight US Pacific; the map pass may use only 60% of a model's daily limit;
  a per-day 429 marks the model exhausted until reset; the writer falls back to the cheap model.
- Posts: one writer request = up to 4 concepts of one book; post + quick check (+ reel when stock is low) per
  concept, all-or-nothing through the quote check; quotes may cite only the units sent for that concept.
  Concepts linked to one seen in another book get a "What this book adds" text post, never a reel.
- Pausing is a flag on the book, separate from its status (importing / mapping / ready).
- App (M4): the feed shows ready text/carousel posts of unpaused books; the Gemini quota line sums all models
  ("Today 14 / 520 free requests"); an empty feed names its reason (no key › no books › map building ›
  quota wait). Imports extract first and store nothing on failure. The background job never reports failure,
  so WorkManager keeps its 6 h rhythm instead of retrying.
- Map pass: ≤60,000 characters per request (a long chapter becomes parts, units never split); one retry on
  invalid JSON; unit numbers outside the chapter are dropped.

## Deferred minors (from reviews; fix when the code is next touched)

- M0–M2: split-chapter part can cite another part's unit; empty API key garbles error scrubbing; odd Gemini
  shapes escape as TypeError; blocked/5xx requests not counted against quota and canSpend/record can race;
  writer per-day 429 falls back only on the next call; EPUB edge cases (damaged entries, no-text EPUB,
  linear="no"/nav as chapters, repeated title heading merged); roman front matter far from numbered pages uses
  file numbers; feed_pack imports the import layer, map files accept unit-less concepts / duplicate ids; no caps
  on concept count or name length. (Paused-status overwrite: fixed in M3, pause is now a separate flag.)
- M3: post createdAt follows write order, not feed order; the 60k request budget can overshoot by one concept;
  a job with no units is still sent; a carousel that falls back to text keeps the carousel's intro body; the
  matcher's link count includes duplicates.
- M4: overlapping refreshes can paint stale data; a fill asked for during a fill is dropped (a new book waits
  for the next fill); feed seen-timers restart when items above are removed and very tall cards are never
  auto-seen; first frame says "No AI set up yet" before loading, and a failed start leaves the splash; imports
  read the whole file on the UI isolate and leave file_picker's cache copy; file type by extension only; the
  same file imported twice at once can delete the first copy; long diagram chains give tiny boxes; progress
  does not update during long fills; after release every schema change needs a version bump + onUpgrade
  (flags table has no index/FK). Saved posts get a list in M8.
- M5: the empty Reels tab says "Pull down" with no pull-to-refresh; status line says "phone voice" when none
  exists; the reel keeps talking behind the "This is wrong" dialog; no audio focus (speaks over music); the
  whole reel rebuilds 10×/s; pause drops the bar to the scene start; setLanguage's result is ignored; tests
  don't check stop-before-speak order or backgrounding on the Reels screen.
- M6: up to 6 check cards at once (kept + 3 new; plan says 3); paused books marked only on the chip, not
  the map nodes; Path topics don't name their book and books sort by id; "2 books" is fixed for 3+ links;
  centring edge cases (resize, filter to a far column); empty state for a filtered book with no concepts;
  review test gaps (minor 7); light-theme contrast of the quiz green #2EB67D (~2.6:1 on white).
- M7: seeing a history card counts its concept as seen; history comes from the first book (by id) for a long
  time; a rewrite uses today's language, not the post's; an "adds" rewrite may use an unseen twin; "Rewriting…"
  shown for history cards; link opening has no guard; `newer.url` not checked against sources; grounding links
  are Google redirect URLs (check display terms before release); `extractJson` vs braces in prose; small RTL
  leftovers. (The committed `app/test/ui/failures/*.png` were untracked and git-ignored in M8.)

## Spike findings

### Text extraction (Task 2, 2026-12-10)

Report: `app/tool/out/extract-report.md` (git-ignored). pdfrx 3.0 / PDFium, run under `flutter test` on Windows
with `pdfrxInitialize(tmpPath: D:\dev\tmp\pdfrx)`.

| Book | Pages | Avg chars/page | Time |
|---|---|---|---|
| Kafka: The Definitive Guide (PDF) | 322 | 2,127 | 2 s |
| Designing Data-Intensive Applications (PDF) | 613 | 2,339 | 4 s |
| Database Internals (PDF) | 590 | 1,292 | 6 s |

- Text is clean and readable; code listings keep their lines. No ligature characters, no ASCII `-\n` breaks.
- **O'Reilly line-break hyphens are U+2010 (`‐`), not `-`**: "ser‐\nvice", "parti‐\ntioned". The normaliser
  must join `‐` + line break. Many curly quotes (4,461 in DDIA).
- **pdfrx has no page-label API.** But O'Reilly pages carry a running footer/header with the printed number:
  `Replication | 97` (Kafka, last line), `28 | Chapter 2: Data Models…` (DDIA, last line). Database Internals
  has no such line. → infer the printed page from that line; fall back to `p. <file page>`.
- **Outlines differ:** Kafka = chapters at depth 0; DDIA = Parts at depth 0 with chapters at depth 1; Database
  Internals = Parts and chapters mixed at depth 0. "Depth-0 entries = chapters" is wrong for DDIA.
- Outline `pageNumber` is 1-based; front-matter entries may say page 0 (no destination).
- No book is near the 200-char image-only threshold (lowest avg 1,292). Some pages are short (17 chars min).
- EPUB (Software Architecture: The Hard Parts): `toc.ncx`, no `nav.xhtml`; one XHTML per chapter; the chapter
  title is itself an `<h1>`, and sections use `h1`/`h2`/`h3`; files are UTF-8 (decode as UTF-8, not bytes→chars).

### Gemini free tier (Task 3) and live map (Task 15)

(pending: the user runs both tools with their key; record model names that worked, request limits seen,
tokens per chapter, and a 5-concept spot-check of units against the PDF)
