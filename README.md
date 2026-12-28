<p align="center"><img src="docs/icon-512.png" width="96" alt="IntBook icon"></p>

# IntBook

Learn the technical books you own, one short post at a time.

**Website:** https://mohamed-ibrahim47.github.io/intbook/ · [Privacy policy](https://mohamed-ibrahim47.github.io/intbook/privacy.html)

IntBook turns your PDF and EPUB books into a feed of short posts, carousels, reels and quick checks.
A concept map puts them in learning order, so each idea comes after the ideas it builds on. It
remembers what you've seen, asks you again about what didn't stick, and shows your progress per book.
An optional history mode adds where an idea came from and why.

It's open source and local-first. There's no IntBook server and no account. The AI comes from a
service you pick, with your own key or plan.

<p>
<img src="docs/screenshots/feed_text.png" width="200" alt="The feed: topic circles, then a post with a diagram">
<img src="docs/screenshots/feed_carousel.png" width="200" alt="A carousel post">
<img src="docs/screenshots/reel_en.png" width="200" alt="A reel">
<img src="docs/screenshots/map_graph.png" width="200" alt="The concept map">
</p>
<p>
<img src="docs/screenshots/thread.png" width="200" alt="A thread about one idea">
<img src="docs/screenshots/quiz.png" width="200" alt="A quick check">
<img src="docs/screenshots/library.png" width="200" alt="The library">
<img src="docs/screenshots/onboarding_1.png" width="200" alt="Choosing the AI service">
</p>

## Download

**[Download IntBook 1.0.0 for Android](https://github.com/mohamed-ibrahim47/intbook/releases/download/v1.0.0/intbook-1.0.0.apk)**
(57 MB, a 64-bit phone with Android 7.0 or newer) · [Release notes](https://github.com/mohamed-ibrahim47/intbook/releases/tag/v1.0.0)

1. Open the link on your phone and download the APK.
2. Open it, and allow installing from your browser or file manager when Android asks.
3. Pick an AI service, paste your key, and add a book.

The APK is signed with this certificate (SHA-256):
`bf3680defc00ff4519a2953b12b098c6a1eadc983ac1b6ccfc188e656a0cbe4a`

## What it does

- **Posts that cite the book.** Every book post quotes the page it comes from, and the app checks that
  each quote really appears on that page before showing the post.
- **Your book's own pages and figures.** Tap a page number to open that page of your book with the quoted sentence
  marked. The book's figures, tables and code examples appear in the feed as posts of their own, as "What does this
  picture show?" questions, and as reels that read the book's words about them. They are cut out of your copy on the
  phone, with no AI request.
- **Learning order.** IntBook builds a concept map of each book, links the same idea across books,
  and writes posts for what you're ready for next.
- **Reels.** Short slides read aloud in English or Arabic by a natural voice that runs on the phone
  ([Supertonic 3](https://huggingface.co/Supertone/supertonic-3), an optional 145 MB download), or by the
  phone's own voice. Nothing is generated as video.
- **A feed that reads like social media.** Posts, diagrams, reels and quick checks in one scroll, with a circle per
  topic that fills up as you read. The numbers are your own progress; there are no invented likes.
- **Threads and Ask.** Everything about one idea in one place. Ask your own question and get an answer with quotes
  from the book, or a plain "that isn't in these pages".
- **Quick checks.** Spaced repetition on what you've seen.
- **History mode (optional).** Where an idea came from and why, with web sources where the AI service
  provides them.
- **Arabic or English posts.** Code and technical terms stay in English.
- **Export and import.** Move your library and progress to another phone in one file. Keys are never
  included.

## Choose how IntBook writes

You pick a service on first run and can switch any time in Settings.

### Gemini (free)

1. Tap **Get my free key**. Google AI Studio opens. Create an API key and copy it.
2. Come back, tap **Paste key**, then **Check and save**. The check uses no tokens.

On Google's free tier, text you send may be used to improve Google's products. A free key has a daily
request limit; IntBook spreads the work over days and shows "Today x / y free requests" in the
Library. Gemini writes history cards from its own knowledge, labelled general
knowledge, because Google's Search grounding terms don't allow storing grounded results.

### Claude API key

1. Tap **Get a key**. The Claude Console opens. Create an API key and copy it. The Claude API is
   billed separately from a Claude plan, in prepaid credit.
2. Pick a model. Each shows a rough price for a 300-page book.
3. Paste the key and tap **Check and save**.

Optionally turn on **Web sources for history cards**; Anthropic bills web searches extra. The Library
shows roughly what you've spent this month, and what each unfinished book will cost to read.

### My Claude Code (coming soon)

Not available in the first release: the app shows it as "Needs setup at release". When it's turned on,
your Claude plan writes the posts through Claude Code on the web, with no API key:

1. Sign in with GitHub in the app. IntBook creates a **private** repo, `intbook-library`, holding the
   extracted text of your books (never the PDF or EPUB files) and your progress.
2. Open that repo in Claude Code and run `/intbook next`. It writes posts into the repo.
3. The app pulls them, checks every quote against the page, and adds them to your feed.

> To try it in your own build, register a GitHub OAuth App (device flow enabled) and put its client id
> in `app/lib/sync/github_config.dart`.

## Privacy

- Your books stay on your phone. Only the pages needed for a post are sent to the AI service you chose.
- Keys and the GitHub token are kept in Android secure storage. They are never logged, never exported
  and never sent anywhere except that service's own API.
- No analytics, no telemetry. The app talks only to the AI service you chose, to GitHub in
  Claude Code mode, and to Hugging Face once if you download the natural reel voice (reading aloud then
  happens on the phone).
- Each service's own terms apply to what you send it.

## Build from source

Requires Flutter 3.47 or newer.

```sh
cd app
flutter pub get
dart run tool/sync_engine.dart   # copies the prompts and schemas from ../engine into the app
flutter analyze && flutter test
flutter run
```

`engine/` holds the prompts and JSON schemas; `library-template/` is the repo Claude Code mode creates.

## License

Apache License 2.0. See [LICENSE](LICENSE). Copyright 2026 Mohamed Ibrahim.
