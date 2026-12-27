# Social-style feed — design

Picked by the user on 2026-12-27 from four drawings ("go with c mix"): option C, the mixed feed, with
option B's topic circles on top and option A's threads inside. Short design for a single release.

## Why

The user wants the posts to feel like a social app, so that people scroll more, "but in useful directed
content". Today every post is the same card with its whole text on it.

## Goals

- Posts look different from each other: text, text with a diagram, a bold statement on a coloured card, a
  swipeable carousel, a reel to play, a poll (quick check), a progress strip.
- A book posts like an account: round picture with its initials, its name, the idea and the page.
- Posts open with a hook and a few lines, then "more".
- Got it (also by double tap), Ask, Save, Share. "This is wrong" moves into the ⋯ menu.
- Topic circles above the feed: checks to review, then topics with their real progress.
- A thread per idea: the lesson, its follow-ups, and the reader's own questions answered from the book.

## Non-goals and rules that stay

- No likes, followers or invented numbers. Every number is the reader's own progress.
- Every teaching claim still comes from the book, with quotes checked by the app. A history card is not signed
  by the book: its text comes from the web or from general knowledge.
- No generated images: the coloured cards are drawn by the app.

## Approaches

| | Trade-off | |
|---|---|---|
| A · Book threads | Least work, but nearly all text | its threads are used |
| B · Picture first | Strongest look, one idea per screen, less learned per scroll | its circles are used |
| **C · Mixed feed** | Most variety, most work | **picked, with both of the above** |

## Decisions (the builder's, open to correction)

- **Got it keeps the post on screen** and turns teal; tapping again takes it back. Got it used to remove the
  card, which is not how a like behaves. Read posts still leave on a pull or the next start.
- **An answered quick check stays** like an answered poll, with "Next check in 7 days". No Continue button.
- Checks, reels and strips are spread through the feed: the first check after the first post, a reel after the
  first post and then every 3 posts, a strip every 6. New ones only ever join below what is already on
  screen, so nothing jumps while reading.
- **Topics** are book chapters. A book whose chapters hold fewer than 2 ideas on average (slide decks) is one
  topic: a circle per slide would only ever say 0 % or 100 %.
- **Ask** sends the idea's pages plus the pages of the same book that share the question's words, to the cheap
  model (one free request). An answer is shown only with at least one quote the app found in the book; the
  quotes are printed under it. It is stored as a post of kind `answer`, in the thread only. It needs a key in the
  app, so it is hidden in Claude Code mode.
- **Colours**: teal still marks progress and actions. The coloured cards use a small set of dark colours with
  white text; amber is kept for "Watch out", indigo for reels. This relaxes "one accent colour only", which the user
  accepted with this option.
- **Text posts may carry one diagram.** New prompts ask for a hook title and an opening that stands on its own;
  posts already written keep their text and only get the new look.
