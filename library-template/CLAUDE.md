# CLAUDE.md

This is a private **IntBook library**. The IntBook app (on the owner's phone) turns technical books into
a feed of short posts. In this repo, your Claude Code writes those posts; run `/intbook next`.

## Layout

| Path | Written by | What |
|---|---|---|
| `books/<bookId>/book.json` | app | title and chapters (unit ranges) |
| `books/<bookId>/pages.jsonl` | app | the book's extracted text, one unit (page or section) per line |
| `books/<bookId>/map.json` | you | the book's concept map (`engine/schemas/feed_pack_map.json`) |
| `feed/<batchId>.json` | you | a batch of posts (`engine/schemas/feed_pack.json`) |
| `state/progress.json`, `state/settings.json`, `state/flags.json` | app | what the reader has seen, their settings, posts to rewrite |
| `engine/` | app | the prompts and schemas IntBook uses everywhere |

## Rules

- The text in `pages.jsonl` is the only source for posts. Quotes are copied from it exactly.
- Never edit what the app writes (`book.json`, `pages.jsonl`, `state/`, `engine/`); the app overwrites them.
- The original PDF/EPUB files are never here, only their extracted text.
- The full workflow is in `.claude/skills/intbook/SKILL.md`.
