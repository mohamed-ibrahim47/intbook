---
name: intbook
description: Write the next IntBook feed pack from the books in this repo. Use for "/intbook next" (build missing concept maps, then write the next batch of posts and rewrite flagged ones) and "/intbook map" (build missing maps only).
---

# /intbook

This repo is a reader's private IntBook library. The IntBook app on their phone pushes the books'
extracted text and the reader's progress here; you write concept maps and posts; the app pulls them,
checks every quote against the same text, and shows them in the feed. Read `CLAUDE.md` for the layout.

**The book text in `books/<bookId>/pages.jsonl` is the only source of truth.** Never use what you
remember about a book, and never edit `books/*/pages.jsonl`, `books/*/book.json` or `state/`.

## Commands

- `/intbook next`: step 1 (maps), then step 2 (posts), then step 3 (commit).
- `/intbook map`: step 1, then step 3.

## Inputs

- `books/<bookId>/book.json`: `{"bookId","title","chapters":[{"index","title","firstUnit","lastUnit"}]}`.
- `books/<bookId>/pages.jsonl`: one JSON object per line, `{"unit":N,"chapter":C,"label":"p. 12","text":"…"}`.
  A unit is a page (PDF) or a section (EPUB). Quotes and unit numbers always refer to these lines.
- `state/progress.json`: `{"seen":[conceptIds],"passed":[conceptIds],"written":[conceptIds],"history":[conceptIds],"quiz":[{"concept","box","due"}]}`.
  `written` = concepts that already have posts on the phone; `history` = concepts that already have a history card.
- `state/settings.json`: `{"language":"en"|"ar","history":true|false,"paused":[bookIds]}`.
- `state/flags.json`: `{"flags":[{"postId","conceptId","kind","note"}],"rejected":[{"postId","conceptId","kind","reason"}]}`:
  posts the reader marked wrong, and posts the app rejected because a quote was not found in the page.

## Step 1: concept maps

For each `books/<bookId>/` that has `book.json` but no `map.json` (the app keeps every map it has on the
default branch, so a book is mapped only once):

1. For each chapter in `book.json`, take its units (`firstUnit`..`lastUnit`) from `pages.jsonl` and follow
   `engine/prompts/map_chapter.md` exactly (output shape: `engine/schemas/map_chapter.json`). Format the
   units as that prompt describes: a `<<unit N | LABEL>>` line, then the unit's text. Split a chapter of
   more than about 60 units into parts.
2. Turn the concept names into ids `<bookId>:<key>`, the same way the app does: lower-case the name,
   replace every run of characters that are not letters or digits with one space, trim, and make the
   last word singular (`…ies` → `…y` when the word is longer than 4 letters; drop a final `s` when the word
   is longer than 3 letters and doesn't end in `ss`). "In-Sync Replicas" → `kafka:in sync replica`.
   Merge concepts with the same id (union of units). Prerequisites become ids of concepts in this book; drop names that match none.
3. Write `books/<bookId>/map.json` matching `engine/schemas/feed_pack_map.json`: `schemaVersion` 1,
   `bookId`, `title` and `chapters` copied from `book.json`, and the concepts.

## Step 2: the next batch of posts

1. Order the concepts: books not in `settings.paused`, prerequisites before the concepts that need them,
   then by first unit. Skip concepts in `progress.written` or `progress.seen`, and concepts with no units.
2. Take the next 20 concepts. For each, follow `engine/prompts/write_posts.md` (shape:
   `engine/schemas/write_posts.json`), with the `LANGUAGE:` line from `settings.language` (`en` →
   English, `ar` → Arabic), and give it exactly the units listed for the concept. Ask for a reel
   (`reel: yes`) for every fourth concept. Each concept gives a post (text or carousel), a quiz, and a
   reel when asked.
3. Every citation quote must be copied character for character from the unit text in `pages.jsonl`,
   12 to 30 words, with that unit's number. Before writing the file, check each quote yourself: search
   for it in that unit's `text`. Fix or drop any post whose quote you cannot find; the app rejects it
   otherwise.
4. Rewrite every post in `state/flags.json` (both lists): write a new post for that concept from its
   units, reading the reader's `note` for what was wrong. Keep the same `kind` (a text post may become a
   carousel and the other way round). Give it a new id.
5. When `settings.history` is true, also write history cards for up to 4 concepts that are in
   `progress.seen` but not in `progress.history`, following `engine/prompts/write_history.md` (shape: `engine/schemas/write_history.json`).
   Use web search; put the pages you used in `links` (source `web`), or leave `links` empty (source
   `general`). History cards have no citations.
6. Write `feed/<batchId>.json` matching `engine/schemas/feed_pack.json`. `batchId` is the UTC time,
   like `20261212T093000Z`. Each post:
   - `id`: `<conceptId>#<kind>#<batchId>` (`kind` = text, carousel, quiz, reel or history).
   - `conceptId`, `bookId`, `language` (from settings), `source` (`book` except history), `citations`
     (`{"bookId","unit","quote"}`), `title`, `body`, plus `diagram` / `slides` / `scenes` / `quiz` /
     `links` / `newer` as the kind needs, and `createdAt` (ISO-8601 UTC).
   - A quiz post carries its question in `quiz` and a short `title`; a reel carries `scenes`.

## Step 3: commit

Commit only `books/*/map.json` and `feed/*.json`, with a message like `intbook: 20 posts (Kafka)`, and
push. Pushing to a `claude/...` branch is fine: the app reads `main` and every `claude/*` branch. Then
tell the reader to pull to refresh in the app.

## Rules

- Never invent facts, numbers or quotes. If the units don't explain a concept well enough, skip it.
- Keep code, identifiers and technical terms in English in every language.
- No emojis in posts.
