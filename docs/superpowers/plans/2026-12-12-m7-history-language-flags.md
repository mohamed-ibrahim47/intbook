# M7 History Mode, Post Language and "This is wrong" Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Optional history cards (where an idea came from and why) with web sources from Gemini Search grounding, falling back to general knowledge tagged 💭; a "Newer sources say …" note when the web disagrees with an older book; posts in English or Arabic (RTL, code LTR); and "⚠ This is wrong" regenerating a post from its pages with the reader's note.

**Architecture:** `AiRequest.webSearch` asks the provider to ground the answer; `AiResponse.sources` returns the pages it used. GeminiProvider adds the `google_search` tool (JSON enforced by the prompt, parsed from text) and falls back to an ungrounded call if the tool is refused. A `HistoryWriter` writes history posts from what the book says plus the web; `FeedFiller` keeps a few ready when history mode is on. The writers read the `language` setting. `Regenerator` rewrites a flagged post with the stricter prompt and the reader's note; the old version is kept as `flagged`.

**Tech Stack:** Dart, http, sqflite, existing engine (prompts/schemas synced by `tool/sync_engine.dart`).

**Spec:** `docs/design.md` §2 (language: English default, Arabic; code and technical terms stay English; posts only; new posts only), §5.4 (history posts: web lookup with links where available, otherwise the AI's own knowledge, tagged; given what the book says and must not contradict it; outdated book → keep the book's version and add a 🌐 "Newer sources say … (link)" note; source labels 📖 / 🌐 / 💭; ⚠ This is wrong regenerates from its pages with the user's flag, stricter prompt; flagged versions kept for debugging).

## Global Constraints

- History posts never change teaching posts; they cite the book's own concept summary/units as context and must not contradict them.
- Source label on every card: `📖 <book>, p. …` (book), `🌐 web` with tappable links (history with sources), `💭 general knowledge` (history without sources).
- Language applies to new posts only; existing posts are never rewritten for it. Quotes stay verbatim from the book (English text).
- Arabic posts: title/body/captions/narration/quiz text right-to-left; code blocks and diagrams left-to-right.
- A regenerated post replaces the flagged one in the feed; the flagged version stays in the DB with status `flagged` and its note.
- Grounded Gemini calls count against the same daily request quota as other writer calls.
- `app/lib/core/` never imports Flutter. Prompts and schemas live in `engine/` and are synced.

## Review Focus

- **Gemini refuses `google_search` together with JSON output** (400): the history request is retried without the tool and the post is tagged 💭. Task 1 test.
- **Grounded answer wrapped in a ```json fence or with prose around it**: JSON still parsed. Task 1 test.
- **History mode turned off**: no history requests are made and unseen history cards leave the feed. Task 2 test.
- **Regeneration fails the quote check twice**: the old post stays visible (marked flagged) and the reader is told it couldn't be fixed. Task 4 test.
- **Language switched to Arabic mid-library**: old English posts stay; new ones are Arabic; an Arabic post's code block stays LTR. Task 3 test.

---

### Task 1: Grounded requests

**Files:** Modify `app/lib/engine/provider.dart` (`AiRequest.webSearch` default false; `class WebSource {String title; String url}`; `AiResponse.sources` default const []), `app/lib/engine/gemini_provider.dart`, `app/lib/engine/json_call.dart` (strip a ```json fence / take the outermost `{…}` before decoding). Test `app/test/engine/gemini_grounding_test.dart`.

Gemini: with `webSearch`, body adds `"tools":[{"google_search":{}}]` and omits `responseMimeType`/`responseJsonSchema`; sources from `candidates[0].groundingMetadata.groundingChunks[*].web{uri,title}` (deduped by url, at most 5). A 400 whose message mentions tools/search/grounding → same request once without the tool (sources empty).
- [ ] Tests: body has the tool and no schema; sources parsed; fenced JSON parsed; 400 → retried without tool, sources empty; request counted once per HTTP call in quota usage.
- [ ] FAIL → implement → PASS; gate; commit `feat(engine): grounded requests`.

### Task 2: History cards

**Files:** Create `engine/prompts/write_history.md`, `engine/schemas/write_history.json` (answer `{items:[{concept, title, body, newer?:{text, url}}]}`), `app/lib/engine/history_writer.dart`; modify `app/lib/core/post.dart` (`List<WebSource> links`, `NewerNote? newer {text, url}`; in feed-pack JSON), `app/lib/engine/feed_filler.dart` (history mode: setting `history` = '1'; after writing, keep `historyTarget = 3` ready history posts, up to 4 concepts per request, only concepts that already have a teaching post; one per concept), `app/lib/engine/prompts.dart` (task list), `app/lib/app/app_state.dart` (`historyMode`, `setHistoryMode(bool)`; history posts shown only when on), `app/lib/ui/post_card.dart` (history card: "HISTORY" label, 🌐 links / 💭 label, newer note box), `app/lib/ui/library_screen.dart` (History mode switch). Tests `app/test/engine/history_writer_test.dart`, `app/test/engine/feed_filler_history_test.dart`, `app/test/ui/history_card_test.dart` (+ golden).

Each history post: kind `history`, source `web` when the response had sources (links = sources) else `general`; citations empty; language from setting.
- [ ] Tests: writer sends webSearch + the concept's summary and units excerpt; web vs general labels; newer note kept; filler writes history only when on and only for taught concepts, not twice; turning it off hides unseen history cards; card shows links / 💭 and the newer note; golden.
- [ ] FAIL → implement → PASS; gate; commit `feat: history cards`.

### Task 3: Post language

**Files:** Modify `engine/prompts/write_posts.md` + `write_history.md` (a `LANGUAGE:` line in the user message: "English" or "Arabic — write all reader-facing text in Arabic; keep code, identifiers and technical terms in English; quotes stay verbatim from the book"), `app/lib/engine/post_writer.dart` and `history_writer.dart` (read setting `language`, default `en`; set `Post.language`), `app/lib/app/app_state.dart` (`language`, `setLanguage(String)`), `app/lib/ui/post_card.dart` + `quiz_card.dart` (RTL for `ar`). Tests `app/test/engine/post_writer_language_test.dart`, `app/test/ui/arabic_post_test.dart`.
- [ ] Tests: request carries `LANGUAGE: Arabic` when set; saved posts have language `ar`; existing posts untouched; Arabic card text RTL and code block LTR; quiz card RTL.
- [ ] FAIL → implement → PASS; gate; commit `feat: post language`.

### Task 4: "This is wrong" regenerates

**Files:** Create `app/lib/engine/regenerator.dart` (`Future<RegenResult> regenerate(String postId, String note)`: loads the post and its concept, runs the writer for that one concept with `flag: note` (stricter instruction + the note + the old post's text), kind kept (text/carousel; reel → reel; quiz → quiz); on success the new post is saved `ready` and the old one set `flagged`; on failure the old post keeps its status and only the flag note is recorded), modify `post_writer.dart` (`WriteJob.flagNote`), `engine/prompts/write_posts.md` (a `FLAGGED:` block), `app/lib/data/repository.dart` (status `flagged` allowed; `replacePost(oldId, newPost)` in one transaction), `app/lib/app/app_state.dart` (`flag()` now regenerates when a provider exists and returns a message), `post_card.dart` / `reel_view.dart` (snackbar "Rewritten from the book" / "Couldn't fix this post; your note is saved"). Tests `app/test/engine/regenerator_test.dart`, `app/test/app/app_state_flag_test.dart`.
- [ ] Tests: the request carries the note and the old text and the strict line; success → new post ready in the old one's place, old one `flagged` (still in DB with note); quote-check failure twice → old post stays, message says so; no provider → note saved only.
- [ ] FAIL → implement → PASS; gate; PROGRESS; commit `feat: this-is-wrong regenerates`.
