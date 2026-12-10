# IntBook progress

## Status

- 2026-12-10: design approved (`docs/design.md`), roadmap `PLAN.md`, M0–M2 task plan
  `docs/superpowers/plans/2026-12-10-m0-m2-foundation.md`. **M0 in progress.**

## Decisions made while building

(none yet)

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

### Gemini free tier (Task 3)

(pending)
