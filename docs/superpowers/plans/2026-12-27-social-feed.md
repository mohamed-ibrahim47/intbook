# Social-style feed Implementation Plan

> Executed inline in one session (superpowers:executing-plans). Steps are the tasks below, test first.

**Goal:** the mixed feed of `docs/superpowers/specs/2026-12-27-social-feed-design.md`, as IntBook 1.3.0.

**Architecture:** pure pieces first (topics, feed order, card looks), then app state, then widgets, then Ask.
Lists in `AppState` keep their meaning; `FeedMix` only decides the order the feed draws them in.

**Tech stack:** Flutter, sqflite, `share_plus` (new).

## Global constraints

- `app/lib/core/` never imports Flutter. Prompts are edited in `engine/`, then `dart run tool/sync_engine.dart`.
- No commit, push or release update: the user hasn't asked.
- White text on every card colour has a contrast of at least 4.5:1.

## Review focus

1. A post, check or reel arriving while the reader is mid-feed must not move what is on screen → Task 2.
2. Text at 1.5x and 2x on a 360 dp screen must not overflow → Task 4.
3. Arabic posts: header, "more" and threads mirror; code stays left to right → Task 4.
4. Ask with no quota, no network, an invented quote, or a question the pages don't answer → Task 5.
5. A slide deck with hundreds of one-page chapters must not give hundreds of circles → Task 1.

## Tasks

1. **Topics** — `lib/core/topics.dart`: `Topic {key, bookId, title, ideas, done, total, next}`,
   `buildTopics(...)`, `shortTopic(title)`, `ringOrder(topics)`. Test `test/core/topics_test.dart`.
2. **Feed order** — `lib/ui/feed_mix.dart`: `FeedMix.arrange(posts, checks, reels, newReels, topicOf)`,
   `built(index)`, `reset()`. Test `test/ui/feed_mix_test.dart`.
3. **State** — `Post.diagram`, `PostKind.answer`; repository `threadPosts`, `threadSizes`, `seenTimes`,
   `setGotIt`, `gotIds`, `dropPost`; `AppState.topics`, `thread`, `toggleGotIt`, polls that stay. Tests in
   `test/app/social_state_test.dart`; the Continue and dismiss tests change with the behaviour.
4. **Cards** — `lib/ui/post_style.dart` (palette, initials, look), `post_parts.dart` (header, actions, "more",
   coloured card), `post_card.dart`, `reel_card.dart`, `quiz_card.dart`, `topic_rings.dart`, `feed_screen.dart`,
   `saved_screen.dart`, `ReelsScreen(startId)`. Tests in `test/ui/`, goldens re-rendered and looked at.
5. **Threads and Ask** — `lib/ui/thread_screen.dart`, `topic_screen.dart`, `lib/engine/asker.dart`,
   `engine/prompts/ask_book.md`, `engine/schemas/ask_book.json`, `Repository.searchUnits`.
   Tests `test/engine/asker_test.dart`, `test/ui/thread_screen_test.dart`.
6. **Hooks** — `write_posts.md`, `write_more.md` and their schemas (hook titles, openings, one diagram).
7. **Finish** — version 1.3.0+5, `docs/design.md`, `PROGRESS.md`, README, full test run, signed APK.
