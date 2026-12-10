# IntBook progress

## Status

- 2026-12-10: design approved (`docs/design.md`), roadmap `PLAN.md`, M0–M2 task plan
  `docs/superpowers/plans/2026-12-10-m0-m2-foundation.md`.
- 2026-12-10: **M0–M2 built** on branch `m0-m2-foundation` (Tasks 1–15, 104 tests, analyze clean): PDF + EPUB
  import with printed page numbers and chapters, quote check, concept map + feed-pack map file, next-concept
  ordering, SQLite storage, Gemini provider with quota planner (Pacific-midnight reset), map-pass prompt and
  resumable map builder. **Waiting on:** the user's two live runs with their Gemini key
  (`tool/gemini_live_check.dart`, `tool/map_live_check.dart`), then the final review and merge to `main`.
- Next: M3 (posts) gets its own detailed plan. It needs: the post-writing prompts + schemas in `engine/`,
  `Prompts.tasks` extended, the quote check wired on every citation, and the writer-tier quota (20/day is tight:
  batch several posts per request).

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
- Map pass: ≤60,000 characters per request (a long chapter becomes parts, units never split); one retry on
  invalid JSON; unit numbers outside the chapter are dropped.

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
