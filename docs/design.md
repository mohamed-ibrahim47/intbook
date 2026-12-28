# IntBook — design

Agreed in a brainstorming session on 2026-12-10. Idea history and market check:
`D:\claude-apps\app-ideas\04-tech-learning-feed.md`. Mockups (fragments, open in a browser):
`docs/mockups/post-types.html`, `docs/mockups/tabs-and-map.html`, `docs/mockups/icon-v4.html` (icon = **E3**).

## 1. What it is and why

A developer gives IntBook the technical books they want to learn (files they own). IntBook turns them
into a **scrollable feed of posts and reels that teach the books**, ordered by a **concept map** so
ideas arrive after what they depend on. It remembers what it has shown, checks what stuck, and shows
progress per topic. Optional **history mode** adds where an idea came from and why.

Why: people scroll anyway; make the scroll teach the books you chose. The user already does this by
hand (`book-notes/`, `read-book`, graphify, LinkedIn posts); IntBook automates that habit.

**What makes it different** (checked 2026-12-10 against ScrollEd, NotebookLM Short Video Overviews,
Bookflix/Watchwise, and open-source bits like TeachTok/ReelRead): open source, local-first,
developer-focused (code, diagrams), a concept map across all your books with seen/passed tracking
and a learning path, and history mode with sources. No competitor combines these.

**Success:** the user uses it daily on their own books (Kafka, DDIA, …) and the map's progress moves.

## 2. Goals, non-goals, anti-goals

**Goals (v1)**
- Android app in **Flutter** (iOS later from the same code).
- Books: **EPUB** and **text PDFs**, added by the user, stored only on the phone.
- Three ways for the AI to write, chosen in onboarding and changeable in Settings:
  **Gemini free key (default)**, **Claude API key**, **Claude Code mode**.
- Feed (text posts, carousels, quick checks, history cards), a separate **Reels** tab, **Map**
  (graph view + learning-path view, toggle), **Library**.
- **Books are the source of truth.**
- Post language setting: English (default), Arabic; code and technical terms stay English.
  **Posts only** — the app's interface stays English in v1 (Arabic UI later). Arabic posts render
  right-to-left with English code blocks left-to-right. Changing the language affects new posts only
  (no quota spent rewriting old ones). Reels are read in the post's language (§5.4).
- Export/import of all app data (move phones without losing progress).
- Public GitHub repo **`intbook`**, Apache-2.0, README with screenshots, setup for each AI option,
  privacy notes. APKs on GitHub Releases.

**Non-goals (v1)**
- No social features (followers, comments, public profiles). The feed is personal.
- No IntBook server, no IntBook account.
- No bundled book content. Demo uses an openly licensed book (e.g. *Pro Git*, CC BY-NC-SA).
- No AI-generated video or images. Reels and diagrams are rendered on the phone.
- No scanned (image-only) PDFs; they need on-device OCR → later.
- No iOS build, no F-Droid / Play Store listing in v1 (later).

**Anti-goals (failure even if it "works")**
- Teaching wrong things confidently.
- Burning the free Gemini quota in a day.
- Free-option setup taking more than ~2 minutes.
- "Log in with Claude": forbidden by Anthropic for third-party apps (their legal page:
  third-party developers may not offer Claude.ai login or route requests through Free/Pro/Max/Ultra
  credentials). Never build it, never collect claude.ai credentials or session tokens.

## 3. Constraints

- **The user will not pay for anything beyond their Claude plan.** The default path must be free.
- Token/quota use must be low: generate ahead in small batches, send only the pages needed.
- Everything on D: during development (see `D:\claude-apps\CLAUDE.md`): Flutter `D:\dev\flutter`,
  JDK `D:\jdk-17`, Android SDK `D:\android-sdk`, caches under `D:\dev\...`.
- Git identity: `Mohamed Ibrahim <mohamed.ibrahim0907@gmail.com>`. Push only when the user asks.
  Never commit keys, keystores, APKs or book files.
- Trademark care: "-book" names and Facebook's blue square are Meta-sensitive; the E3 icon is
  white-on-black with no Facebook look. Don't use Anthropic/Claude/Google logos as part of IntBook's
  branding; plain-text "works with Claude / Gemini" is fine.

## 4. Approaches considered

| Approach | Trade-off | Verdict |
|---|---|---|
| **Flutter** | One codebase for Android + iOS later; user shipped LinkVault in Flutter on this machine; libraries for PDF/EPUB text, secure storage, TTS, graph view, animation. PDF text extraction slightly rougher than the best Android library. | **Chosen** |
| Kotlin + Compose (Android-native) | Same stack as Rekey/Vision Assistant; best PDF library (PdfBox-Android) and native TTS/Keystore. iOS later = rewrite or Kotlin Multiplatform. | Rejected: iOS later costs much more |
| Installable web app (PWA) | Easy for contributors, but limited storage for big books, no reliable background work, weaker key storage. | Ruled out |

AI-service options considered: Claude API key only (rejected as default: separate paid Console
account), Claude Code skill only (needs Claude Code + GitHub), Gemini free tier (chosen default),
Groq / OpenRouter free (lower limits or ~1 book/day of tokens), on-device model e.g. Gemma (too weak
and slow for dense technical books). Decision: all three of Gemini free / Claude API / Claude Code,
behind one interface.

## 5. Decisions

### 5.1 AI services ("providers")

All three produce the **same feed pack** (§5.6) using the **same prompts and schemas** from the
repo's `engine/` folder (§5.7).

| Provider | Who it's for | How it runs | Cost to user |
|---|---|---|---|
| **Gemini free** (default) | Anyone | App calls Gemini API directly with the user's AI Studio key | Free. Free tier: Google may use content to improve products (human review possible) |
| **Claude API key** | People who want better quality and will pay | App calls Anthropic Messages API with the user's Console key | Pay per token, prepaid; shown as "≈ $X per book" before adding a book |
| **Claude Code mode** | People with a Claude plan + GitHub | The user's own Claude Code (cloud via claude.ai/code or the Claude app, or on a PC) runs the `/intbook` skill on a private GitHub repo; the app syncs from that repo | Only their Claude plan usage |

Facts checked 2026-12-10 (re-check in AI Studio / Console when building):
- Gemini free-tier text models listed on the official pricing page: Gemini 4 Hydrogen, Gemini 3.8 Flash,
  Gemini 3.6 Flash, Gemini 3.5 Flash-Lite (plus older Flash-Lite and Gemma 4). Egypt is a supported
  country. Official page gives no free requests/day numbers (blogs: ~20/day 3.8 Flash, ~500/day
  Flash-Lite — unverified). Google Search grounding: rate-limits page states a default of 1,500
  requests/day per project (verify it applies on the free tier).
- Claude models: Haiku 5.5 ($0.10 / $0.50 per M tokens), Sonnet 5.5 ($2 / $10), Opus 5.5 ($4 / $20).

**Model choice per task (builder may tune):** cheap/fast model for the map pass and cross-book matching;
better model for writing posts. Gemini: map = 3.5 Flash-Lite, posts = 3.8 Flash (fall back to
Flash-Lite when its daily quota is used). Claude: user picks the model in Settings with ≈ cost/book
shown next to each option; default — see §8.

**Rough cost of one ~400-page book** (estimate, ~500K input + ~70K output tokens total, all posts):
Haiku 5.5 ≈ $0.09, Sonnet 5.5 ≈ $1.7, Opus 5.5 ≈ $3.4. Claude map pass may use the Message Batches
API (50% cheaper, not urgent). Gemini: ≈ 1 request per chapter for the map + ≈ 1 request per 3–5
concepts for posts → ~40–60 requests per book, spread over days by the quota planner (§5.5).

**Keys:** stored only in Android secure storage (`flutter_secure_storage`). Never logged, never in
exports, never sent anywhere except the provider's own API.

### 5.2 Onboarding

First run: welcome → "How should IntBook write?" (Gemini free preselected / Claude API key / My Claude
Code) → setup for that choice → "Add your first book" → language + history mode toggles.

- **Gemini free (~1 min):** "Get my free key" opens AI Studio's API-key page in the browser → user
  creates and copies a key → on return the app offers to paste from the clipboard → validates with a
  zero-token call (list models) → saves → shows the privacy notice ("On Google's free tier, text you
  send may be used to improve Google's products. Your books are never sent whole, only the pages
  needed.") with "OK, continue".
- **Claude API key:** same pattern, pointing to the Claude Console key page; one line saying the API
  is billed separately from a Claude plan; model picker with ≈ cost per book.
- **Claude Code mode:**
  1. Sign in to GitHub with the **device flow** (app shows a code, user types it on github.com; no
     password or client secret in the app; the repo registers a GitHub OAuth App for its client id).
  2. App creates a **private** repo `intbook-library` from the template (§5.7) containing the
     `/intbook` skill, `engine/`, and instructions.
  3. Books are added **only in the app**. The app uploads the **extracted page text**
     (`books/<bookId>/pages.jsonl`, one line per page/section, the same text the app's quote check
     uses), never the original PDF/EPUB file.
  4. App shows "Open Claude Code" (claude.ai/code or the Claude app) with `/intbook next` ready to copy.
  5. Claude Code writes the next feed pack into `feed/` and commits; the app pulls it on open / on
     pull-to-refresh.
  Optional later: a Claude Code scheduled task runs `/intbook next` weekly.

  **Two-way sync (decided while reviewing):** the skill needs state that lives on the phone, so the app
  also pushes `state/progress.json` (seen / passed concept ids, quiz schedule summary), `state/flags.json`
  (⚠ flags and posts that failed the quote check, to be rewritten on the next run) and
  `state/settings.json` (language, history mode, paused books). The skill reads those, never the
  original book file, so its quotes and page numbers match the app's. The app still runs the quote
  check on every imported post. In this mode the book's extracted text lives in the user's **private**
  GitHub repo as well as on the phone; onboarding says so.

### 5.3 Books, the concept map, and the order of the feed

1. **Import:** extract text per page (PDF via pdfrx/PDFium; EPUB via its spine/chapters). Store the
   original file + extracted text locally. Reject image-only PDFs with a clear message.
   **What a "page" is (decided while reviewing):** PDF text is stored per file page, together with the
   book's printed page label when the PDF has page labels (citations show the printed number so it
   matches the user's copy; file page used as fallback). EPUB has no fixed pages: text is stored per
   section (chapter + heading + paragraph index) and citations read "§ Chapter 5 › Replication". The quote
   check runs against whichever unit the citation points to.
2. **Chapters:** from the PDF outline/bookmarks or EPUB table of contents; fallback windows of ~20 pages.
3. **Map pass (once per book, up front):** one cheap request per chapter returns concepts:
   `{name, one-line summary, prerequisites (concept names), pages}`. Long chapters are split.
   Posts start from the part already mapped (user's phone test, 2026-12-25; §5.5). The cost: a prerequisite
   explained later in the book is not known yet for the first posts.
4. **Merge:** dedupe concepts within the book; when a book's map is done, one request matches its
   concepts against the existing map ("replication" in book A ≈ "replicas" in book B). Merged concepts
   are marked "in 2 books" on the map; the user can split a wrong merge.
5. **Order:** the feed follows the concept graph (prerequisites first), **not chapter order**, mixing
   all active books. "Next" = unseen concepts whose prerequisites are seen. A concept already seen
   from another book gets a short **"you've seen this; here's what this book adds"** post.
6. Books can be paused (excluded from feed and generation).

### 5.4 Posts and the source-of-truth rules

Post kinds (mockup `post-types.html`; they look as in §5.8 "The feed"):

| Kind | Where | Content |
|---|---|---|
| Text post | Feed | A hook title, a short explanation + code blocks, sometimes one diagram |
| Carousel | Feed | 3–6 slides with diagrams, swiped sideways |
| Quick check | Feed | Multiple-choice question on a concept seen days ago, drawn like a poll |
| History card | Feed (history mode on) | Origin/why of a concept, with sources |
| Reel | **Reels tab**, and as a card in the feed | Full-screen ~1 min: animated diagram scenes + captions, read aloud by the natural voice (or the phone's TTS); swipe up for next |
| Answer | The idea's thread | The reader's own question, answered from the book ("Ask") |

**Books are the source of truth:**
- Teaching posts (text, carousel, reel, quick check) are written **only from the pages the map
  recorded** for that concept and cite them ("📖 Kafka: The Definitive Guide, p. 112–115").
- **Free grounding check:** the writer must attach to each claim a short verbatim quote + page; the
  app checks the quote really appears in that page's extracted text (string match after normalising
  whitespace/hyphenation). Posts that fail are regenerated once, then dropped. No extra tokens.
- **Ask (user's pick, 2026-12-27):** a question about an idea is one request to the cheap model with the idea's pages and
  the book pages that share the question's words. The answer is shown only with at least one quote that is really on
  those pages; otherwise the app says it isn't there. Answers stay in the thread, never in the feed or a feed pack.
- **History posts:** web lookup with links where available (Claude Code's own web search; Claude API
  web search only if the user enables it, since it's billed extra), otherwise the AI's own knowledge,
  tagged. Gemini writes them from its own knowledge: Google's Search grounding terms allow grounded
  results only shown with their Search Suggestions and never stored, and IntBook stores every card
  (decided in M11). They are given what the book says about the concept and
  must not contradict it.
- **Outdated book:** if a web lookup finds newer facts, keep the book's version and add a
  🌐 "Newer sources say … (link)" note. Never rewrite book content with web facts.
- Source labels on every post: 📖 book · 🌐 web (with links) · 💭 general knowledge.
- **⚠ This is wrong:** regenerates the post from its pages with the user's flag, stricter prompt;
  flagged versions are kept for debugging.

Diagrams (carousels, reels) are a small JSON description (boxes, arrows, highlights, captions)
rendered by Flutter — never generated images.

**The book's own figures (user's pick, 2026-12-27).** A text post (a lesson, or a follow-up without its own large-type
card) shows a figure of the pages it cites, on white with the book's caption; it takes the place of a drawing made for
the post.
- *Which one:* "Figure 5-3" stands within 120 characters of the quote; or within 300 and the caption shares a word with
  the post; or the caption on a cited page speaks of the idea (two shared words, one of them from the idea's name). A
  figure is shown by one post only.
- *Cutting it out of a PDF:* from the caption the app goes up (or down, or sideways, if the caption stands on top or
  beside) to the nearest paragraph and takes what is drawn there. If the edge of the cut would run through something, or
  the page is a photograph, or there is only text, the post shows no picture: none is better than half of one.
- *When:* behind everything else, one post at a time, once (setting `figure:<post>`; images in the app's own folder, not
  in the export: they are cut again). No AI request, and nothing leaves the phone. A post on screen never changes: a
  figure found too late shows after the next pull or start.
- **The page itself:** a tap on the page number, on the figure, or "Open the page in the book" in the ⋯ menu opens the
  PDF at that page with the quotes marked; an EPUB, which has no pages, opens the section with its pictures. A quick
  check leads to its page only once it is answered.

**Every picture of the book is a post (user's pick, 2026-12-28).** The figures above only decorate a lesson, so most
pictures of a book would never appear. The app therefore also makes posts out of the pictures themselves: figures, and in
PDFs also tables and code examples, that have a caption ("Figure 5-3.", "Table 4-1.", "Example 3-2").
- *Three forms, mixed:* of every four pictures two are plain posts (the picture edge to edge, its caption as the title, the
  book's own sentences about it in quotes), one is "What does this picture show?" with three captions of the same book, and
  one is a reel that keeps the picture on screen while the voice reads those sentences. What can't be a question or a reel
  becomes a plain post. All three are `PostKind.figure`, so they never count as lessons or reels when the app decides
  whether to ask the AI for more, and a guess doesn't count for the spaced checks.
- *Place:* one picture after every second post, never before the lesson on its idea. When the posts run out (quota, no key)
  the pictures left follow at the end. Nothing already on screen moves.
- *Left out:* pictures that can't be cut cleanly, tables and code over two pages or too tall to read on a phone, pictures a
  lesson already shows, and pictures of ideas without a lesson.
- *Words:* only the book's. No AI request, and nothing leaves the phone. The export holds the posts but not the images; the
  other phone cuts them out of its copy of the book again. "This is wrong" makes no sense here; its place is taken by
  "Hide this picture".

### 5.5 Tracking, spaced checks, and quota

- **Seen:** a post on screen ≥ ~3 s (reels: ≥ 50% watched). ✓ Got it also marks seen; the post stays where it is.
- **Passed:** concept's quick check answered correctly. Checks are scheduled after 1, 3, 7, 14 days
  (simple Leitner boxes); a wrong answer resets the box.
- Map colours: not seen / seen / passed; the next concept is marked with the bookmark-ribbon accent.
- **Nothing to read yet (phone test, 2026-12-25):** the first two lessons are one-concept requests to the cheap
  model, so the first post and reel take one small answer. While a fill runs, Feed, Reels and Library show the
  step, a clock and the last failure; "Coming up" lists untaught concepts with the map's one-line summary (labelled
  as AI summaries: they are not quote-checked). A writer model that doesn't answer in 90 s is replaced by the
  cheap one for the rest of the fill.
- **No endless loading (user's phone test, 2026-12-27):** a fill can run for many minutes, so something moves only
  where the reader is really waiting: an empty Feed or Reels, and the very end of them. With unread posts the feed
  shows nothing, and Library says what is being written without a spinner or a clock. A pull ends as soon as the
  feed is laid out anew; the writing goes on behind it (a Claude Code sync is still waited for).
- **Generate ahead:** keep ~20 unseen posts ready across active books (plus a few reels). Refill while
  the app is open and in a background job (Android WorkManager, on Wi-Fi/charging by default).
- **Endless feed (user's phone test, 2026-12-24):** the reader never has to refresh. Reading or skimming
  near the end writes more; each concept gets a lesson, then up to three follow-up rounds of three posts
  (example, pitfall, why / compare, recall, steps / deep dive, scenario, summary), half of each refill new
  concepts and half follow-ups. Follow-ups pass the same quote check; a failing one is left out. With a
  paid Claude API key there are no follow-ups, so the "≈ $X per book" estimate holds; Claude Code mode
  still writes one lesson per concept.
- **Posts before the map is done (user's phone test, 2026-12-25):** a fill maps until a new book has 4 concepts,
  writes, then goes on in slices of 6 map requests with writing in between. Follow-ups, history cards aside,
  wait for the end of the map; so does linking to other books. Books cut into more than 60 chapters (slide
  decks list every slide) have neighbouring chapters of up to 3 pages read together, 12 pages a request.
- **Natural reel voice (2026-12-25):** Supertonic 3 (31 languages, one model for English and Arabic, reads
  English terms inside Arabic) through sherpa-onnx, on the phone. Not in the APK: 145 MB, downloaded once from
  a pinned Hugging Face revision when the reader asks, SHA-256 checked, resumable. Made in its own isolate, a
  scene ahead; any failure falls back to the phone's voice. Compared on a PC: Kokoro took 4 s per second of
  speech (Supertonic under 1) and has no Arabic.
- **Automatic retry:** a failed update is tried again by itself after 30 s, 1, 2, 5, then every 15 min
  (12 tries, and again when the app is reopened), and just after the free quota resets. When the Gemini
  writer model is overloaded or used up for the day, the same request goes to the cheap model.
- **Quota planner:** tracks requests and tokens per provider per day (Gemini RPD resets at midnight
  Pacific); never spends more than a set share of the daily free quota on the map pass, so the feed
  keeps flowing. Library tab shows "today 14 / ~500 requests" for Gemini, spend so far for Claude.
- Grouping: several concepts per post-writing request to save requests.

### 5.6 Feed pack format

The unit every provider produces: versioned JSON (`schemaVersion`), validated by the app before import.
- `books/<bookId>/map.json`: chapters, concepts, prerequisites, page ranges, cross-book merges.
- `feed/<batchId>.json`: posts with kind, concept id, book id, source label, citations
  `{page, quote}`, content (text/markdown with code, slides, reel scenes, quiz), language.
In-app providers write the same structures straight into the local database; Claude Code mode writes
them as files in the repo and the app imports them.

### 5.7 Repo layout and engine

Public repo `intbook`:
- `app/` — Flutter project.
- `engine/` — prompts (one file per task: map pass, cross-book match, write posts, write history,
  regenerate after flag), JSON schemas for map and posts, model-per-task defaults.
- `library-template/` — what gets copied into a user's private `intbook-library` repo:
  `.claude/skills/intbook/SKILL.md` (commands: `/intbook next` = build missing maps, then write the
  next batch and rewrite flagged posts; `/intbook map` = (re)build maps only),
  `CLAUDE.md` explaining the repo, a copy of `engine/`, empty `books/` and `feed/`.
- `docs/` — this design, mockups, screenshots. `README.md`, `LICENSE` (Apache-2.0).
- Project `CLAUDE.md` + `PROGRESS.md` (same convention as the user's other apps).

### 5.8 App screens and theme

- Bottom tabs: **Feed · Reels · Map · Library** (mockup `tabs-and-map.html`); Settings from Library.
- **Map:** toggle between **Graph** (boxes + arrows, zoom, filter by book, "in 2 books" marker) and
  **Learning path** (per-topic path with % and "next", Duolingo-style).
- **Names (user's phone test, 2026-12-27):** a chapter name stored in the file is shown only if it tells a reader something.
  "img_01", "Slide 12" or "Part 3" don't: such neighbouring chapters are joined into parts of about 8 ideas, called by
  the idea most of the others build on (`core/chapter_names.dart`; circles, progress strips, learning path, page labels).
- **The feed (user's pick, 2026-12-27: "C mix", `docs/superpowers/specs/2026-12-27-social-feed-design.md`):** posts,
  quick checks, reels and progress strips in one list, signed by the book, with topic circles on top and a thread per
  idea (lesson, follow-ups, reels, the reader's questions). New things join only below what was already drawn. No
  made-up likes, followers or numbers: every number on screen is the reader's own progress.
- **Library:** books with progress, map-building status, pause, active provider, today's quota,
  history-mode switch; "＋" to add a book.
- **Icon:** E3 — bookmark-ribbon "I" with rounded corners beside a rounded bold "B", white on black
  (`icon-v4.html`, symbol `E3`). Final vector redrawn cleanly at build time.
- **Theme matches the icon:** dark by default (pure black, white text), light theme swaps them.
  One accent colour only, for progress states and the "next" bookmark; everything else monochrome, except the
  picture cards in the feed: six dark colours with white text (contrast over 7:1), amber for "Watch out" and indigo
  for reels.
  Exact shades tuned in a mockup during the build. **Accent: teal** (`#2DD4BF` on black with dark text
  `#04201C`, `#0E9384` on white with white text; user's pick, 2026-12-14, replacing violet so the app
  looks unlike Buddy; crimson was tried and dropped as too alarm-like for long reading). Errors stay red `#E5484D`.

### 5.9 Data and privacy

- Local database (SQLite; e.g. drift): books, chapters, pages, concepts, edges, merges, posts,
  seen events, quiz schedule, flags, provider usage, settings.
- Export/import: one archive of the database + book files (keys excluded).
- No analytics, no telemetry. Network calls only to the chosen provider (GitHub in Claude Code mode, and Hugging Face
  for the optional voice download).

## 6. Risks to test early (spikes before the feature work)

1. **PDF/EPUB text quality** on the user's real books (Kafka: The Definitive Guide, DDIA): page
   numbers, code blocks, hyphenation, headers/footers. The quote check depends on it.
2. **Gemini free limits in practice** for the chosen models (requests/day, tokens/min), and whether
   Search grounding works on the free tier.
3. **Claude Code mode round trip:** Claude Code on the web usually pushes to a new `claude/...` branch,
   not `main`. Decide how the app finds new feed packs (read the newest branch, or the skill opens a
   PR the app merges via the GitHub API). Also GitHub file-size limits for big PDFs (100 MB/file).
4. Map-pass quality with the cheap models (prerequisites sensible? concept names stable?).

## 7. Left to the builder

Package choices (PDF, EPUB, graph view, TTS, database), state management, the exact prompts, the
diagram JSON shape, the Leitner intervals' fine tuning, background-job details, how many concepts per
request, version/milestone split (one milestone at a time, like the user's other apps), test strategy
(fake provider for pipeline tests), exact accent colour.

## 8. Build order and release (user's answers, 2026-12-10)

- **All three providers ship in v1** ("go with all versions"). Build order (builder's call):
  shared pipeline + **Gemini free** first, then **Claude Code mode**, then **Claude API key**.
- **Claude models: all offered** (Haiku 5.5 / Sonnet 5.5 / Opus 5.5). No preselected default:
  onboarding asks the user to pick, with ≈ cost per book next to each; changeable in Settings.
- **No APK until everything is finished.** During the build, verify with `flutter test`
  (unit, widget and golden/screenshot tests with a fake provider). The first APK is built once all
  milestones are done, then the user tests it on their phone.
