# M6 Map Tab and Quick Checks Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Quick checks come back on a Leitner schedule (1, 3, 7, 14 days) and mark concepts passed; the Map tab shows every concept as a graph (zoom, filter by book, "in 2 books" marker) or as a learning path per topic (% and "next"), coloured not seen / seen / passed.

**Architecture:** A pure-Dart `Leitner` schedule in `core/` plus a `quiz_state` table. A concept's check is scheduled when the concept is first seen; due checks appear at the top of the feed as quiz cards. A `MapModel` (pure Dart, `core/map_model.dart`) turns the concept map + seen + passed into graph nodes (state, next, linked) with a layered layout and into a learning path (book → chapter topics → ordered concepts). `MapScreen` renders either view.

**Tech Stack:** Flutter, sqflite, existing ConceptMap / nextConcepts / AppState / DiagramView painter ideas.

**Spec:** `docs/design.md` §5.4 ("Quick check | Feed | Multiple-choice question on a concept seen days ago"), §5.5 (Passed; checks after 1, 3, 7, 14 days, simple Leitner boxes; a wrong answer resets the box; map colours not seen / seen / passed; next concept marked with the bookmark-ribbon accent), §5.8 (Map: Graph with zoom, filter by book, "in 2 books" marker; Learning path per topic with % and "next"). Mockup `docs/mockups/tabs-and-map.html` cards A and B.

## Global Constraints

- Leitner intervals exactly 1, 3, 7, 14 days. Box 0 = due 1 day after first seen. Correct → next box; after the 14-day check the concept needs no more checks. Wrong → back to box 0 (due in 1 day).
- Passed = the concept's quick check answered correctly at least once (stays passed after a later wrong answer; the box resets only).
- Map colours: not seen (outline only), seen (accent tint), passed (solid accent); "next" = accent ring + bookmark icon. One accent colour (theme primary); the rest monochrome.
- At most 3 quick checks at the top of the feed at once; a check needs its quiz post (held quiz posts, saved in M3).
- "Learning path" topic = the book's chapter; concepts ordered by their first unit; % = (seen or passed) / all in the topic.
- `app/lib/core/` never imports Flutter.

## Review Focus

- **A quiz answered, then the app restarts the same day**: the check does not come back until its next due date. Task 1 test.
- **A concept with no quiz post** (writer dropped it) is never scheduled as a due check. Task 1 test.
- **A map with 200 concepts** lays out without overlaps and stays scrollable/zoomable without frame errors. Task 3 + Task 4 tests.
- **A cycle in prerequisites** doesn't hang the layered layout. Task 3 test.
- **Paused books** stay on the map (progress is still progress) but are dimmed and marked "paused"; their checks don't come due. Task 1 + Task 4 tests.

---

### Task 1: Leitner schedule and quiz state

**Files:** Create `app/lib/core/leitner.dart`; modify `app/lib/data/database.dart` (`quiz_state(concept_id TEXT PRIMARY KEY, box INTEGER NOT NULL, due TEXT, passed INTEGER NOT NULL DEFAULT 0)`), `app/lib/data/repository.dart`. Test `app/test/core/leitner_test.dart`, `app/test/data/quiz_repository_test.dart`.

**Produces:**
- `const leitnerDays = [1, 3, 7, 14];` `({int box, DateTime? due}) nextCheck({required int box, required bool correct, required DateTime at})` — correct: box+1, due = at + leitnerDays[box+1] days, or due null when box+1 == 4 (done); wrong: box 0, due at + 1 day.
- Repository: `markPostSeen` also inserts `quiz_state(concept, box 0, due seen+1d)` if absent; `Future<List<Post>> dueQuizzes(DateTime now, {int limit = 3})` (held quiz posts whose concept is due ≤ now, oldest due first, one per concept, unpaused books only); `Future<void> recordAnswer(String conceptId, bool correct, DateTime at)`; `Future<Set<String>> passedConcepts()`.
- [ ] Tests: nextCheck table (box 0 correct → box 1 due +3 d; box 3 correct → done; any wrong → box 0 +1 d); seen schedules +1 d; not due before, due after; answered → next due later, not returned again the same day; concept without quiz post never returned; passed set survives a later wrong answer; paused book's checks hidden.
- [ ] FAIL → implement → PASS; gate; commit `feat(core): leitner schedule and quiz state`.

### Task 2: Quick checks in the feed

**Files:** Modify `app/lib/app/app_state.dart` (`List<FeedItem> checks` from `dueQuizzes(now)`; `Future<void> answer(String postId, int option)` records and keeps the card with its result until dismissed; `FeedItem.answered` (int?)), create `app/lib/ui/quiz_card.dart`, modify `feed_screen.dart` (checks first, under a "Quick check" label). Tests `app/test/app/app_state_checks_test.dart`, `app/test/ui/quiz_card_test.dart` (+ golden `goldens/quiz.png`).

- [ ] Tests: due checks listed before posts; answering correct marks passed and shows "Correct" + explanation; wrong shows the right option highlighted; the card stays until "Continue" (dismissCheck) and is gone after; answered checks don't come back on refresh the same day; golden.
- [ ] FAIL → implement → PASS; gate; commit `feat(app): quick checks in the feed`.

### Task 3: Map model

**Files:** Create `app/lib/core/map_model.dart`. Modify repository: `Future<Map<String, int>> conceptChapters()` (concept → chapter of its first unit) and `Future<Map<String, int>> conceptFirstUnit()`. Test `app/test/core/map_model_test.dart`.

**Produces:**
- `enum ConceptState { notSeen, seen, passed }`
- `class MapNode { String id, bookId, name; ConceptState state; bool next; bool inOtherBook; Offset-free: double x, y }` (x, y in layout units: column = prerequisite depth, row within column).
- `MapModel.build({required ConceptMap map, required Set<String> seen, required Set<String> passed, required Map<String,int> chapterOf, required Map<String,int> firstUnit, required Map<String,String> chapterTitles (key '$bookId#$index'), String? book})` → `nodes`, `edges` (prereq → concept), `nextId` (first of `nextConcepts(map, seen, count: 1)`), `path`: `List<PathTopic{bookId, title, List<MapNode> steps, double percent}>`.
- Layout: depth = longest prerequisite chain (cycle-safe, capped at n rounds), columns at most 12 rows tall wrap into extra columns; `width/height` in units for the canvas.
- [ ] Tests: states/next/inOtherBook set right; filter by book keeps only its nodes and edges; 200 nodes: no two at the same (x, y); cycle terminates; path topics ordered by chapter, steps by first unit, percent counts seen+passed.
- [ ] FAIL → implement → PASS; gate; commit `feat(core): map model`.

### Task 4: Map screen

**Files:** Create `app/lib/ui/map_screen.dart`; modify `app/lib/app/app_state.dart` (`MapModel? mapModel` built in refresh with `mapBook` filter; `setMapBook(String?)`), `main.dart` (Map tab). Test `app/test/ui/map_screen_test.dart` (+ goldens `map_graph.png`, `map_path.png`).

`MapScreen`: AppBar "Map" with SegmentedButton Graph / Path; filter chips (All + one per book; paused books dimmed with "paused"). Graph: `InteractiveViewer` (minScale 0.3, maxScale 2.5, constrained false) over a `SizedBox(width: w*160, height: h*64)` with a CustomPainter for arrows and positioned boxes (130×44) coloured by state; next has a 3 px accent ring and a bookmark icon; "in 2 books" shows a small "2 books" chip. Path: list of topics with title, `NN %`, progress bar, steps (circle: ✓ passed, ● seen, ○ not seen, ▶ next, bold "· next"). Empty state when no concepts.
- [ ] Tests: toggle switches views; filter chip limits nodes; 200-node graph renders without exceptions; next node shows the bookmark; path shows "62 %"-style percent and "· next"; goldens for both views.
- [ ] FAIL → implement → PASS; gate; PROGRESS; commit `feat(ui): map screen`.
