# IntBook: build plan (roadmap)

Spec: `docs/design.md` (approved 2026-12-10). Status and decisions made while building: `PROGRESS.md`.
Each milestone gets a detailed task plan in `docs/superpowers/plans/` when it starts; only M0–M2 are
detailed now: `docs/superpowers/plans/2026-12-10-m0-m2-foundation.md`.

**Release rule (user, 2026-12-10): no APK until every milestone below is done.** Verify each milestone
with `flutter analyze && flutter test` (unit, widget, golden screenshot tests with a fake AI provider).

| # | Milestone | Ends with |
|---|---|---|
| M0 | Project setup + early tests (spikes) | Flutter app + `engine/` folder + git; report on PDF/EPUB text quality of the user's real books; Gemini free models/limits checked live (if a key is given) |
| M1 | Core engine: books in, text out | Text units (PDF pages / EPUB sections) with citation labels, chapters, image-only PDF rejection, quote check, feed-pack JSON, SQLite storage — all tested |
| M2 | Concept map with Gemini | Provider interface, Gemini provider, quota planner (Pacific-midnight reset), map pass per chapter, in-book merge, "what's next" ordering — tested with a fake provider |
| M3 | Writing posts | Post writer for text / carousel / quick check / reel script; quote-check gate (regenerate once, then drop); "you've seen this, here's what this book adds"; cross-book concept matching; generate-ahead (~20) + background job |
| M4 | App shell, theme, Feed + Library | E3 icon + black/white theme with one accent; bottom tabs; Feed with text posts and carousels; seen tracking (≥ 3 s); Library: add book (file picker), progress, map status, pause; golden tests |
| M5 | Reels | Reels tab: diagram JSON renderer, animated scenes, captions, phone TTS (English + Arabic voices), swipe up; seen = ≥ 50% watched |
| M6 | Map tab + quick checks | Graph view + learning-path view with toggle; not seen / seen / passed colours, "next" bookmark; Leitner quick checks 1/3/7/14 days |
| M7 | History mode, language, flags | History cards with Gemini Search grounding → fallback tagged 💭; "newer sources say" note; Arabic posts (RTL, code LTR); ⚠ This is wrong → regenerate with flag |
| M8 | Onboarding, Settings, export | First-run flow (Gemini key: open AI Studio, paste from clipboard, zero-token check, privacy notice); Settings; export/import archive (no keys) |
| M9 | Claude Code mode | `library-template/` + `/intbook` skill; GitHub device-flow sign-in; create private `intbook-library`; push page text + state, pull feed packs; handle `claude/...` branches |
| M10 | Claude API key | Messages API over HTTP (no official Dart SDK); model picker Haiku 5.5 / Sonnet 5.5 / Opus 5.5 with ≈ cost per book, no preselected default; usage shown in Library |
| M11 | Release | README (screenshots, setup per AI option, privacy), Apache-2.0, all icon sizes, signed release APK (first APK), user phone test; public GitHub repo `intbook` only when the user says push |
