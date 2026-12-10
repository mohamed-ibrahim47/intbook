# CLAUDE.md

IntBook: an open-source Flutter app that turns the technical books a developer owns (PDF/EPUB) into a
feed of posts and reels that teach them, ordered by a concept map, with progress tracking and an
optional history mode. AI comes from the user's own Gemini free key, Claude API key, or their own
Claude Code (via a private GitHub repo). The parent `D:\claude-apps\CLAUDE.md` holds the toolchain,
no-C: and git identity rules.

**Read `PROGRESS.md` first, then `docs/design.md` (source of truth) and `PLAN.md` (roadmap).**
Detailed task plans live in `docs/superpowers/plans/`.

## Commands (run in `app/`)

```sh
export TEMP='D:\dev\tmp' TMP='D:\dev\tmp' GRADLE_USER_HOME='D:\dev\gradle-home' PUB_CACHE='D:\dev\pub-cache'
dart run tool/sync_engine.dart       # after editing anything in ../engine
flutter analyze && flutter test      # the gate: must stay clean / all green
```

## Hard rules

- **No APK builds until every milestone in PLAN.md is done** (user's rule, 2026-12-10).
- `engine/` (repo root) is the single source of prompts and schemas; `app/assets/engine/` is a copy
  made by `tool/sync_engine.dart`, checked by `test/engine_sync_test.dart`.
- `app/lib/core/` never imports Flutter.
- Never commit book files, API keys, `tool/out/`, APKs or keystores. Keys come from the
  `INTBOOK_GEMINI_KEY` env var in live checks, which the user runs themselves with `!`.
- The user's real test books are in `D:\claude-apps\books` (read only, never copied into the repo).
- Local git only (`main`), identity `Mohamed Ibrahim <mohamed.ibrahim0907@gmail.com>`. Push only when the
  user asks; the public GitHub repo `intbook` is created at release (M11).
