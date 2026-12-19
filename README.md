# Loom

A learning app for **connections, not facts**. Loom asks you a question, you
explain the answer out loud in your own words, and it tells you what landed —
then adds exactly one thread you skipped. Afterwards you rate yourself, and
that decides when the topic comes back.

It never grades you. And it only ever asks about material you have actually
seen.

> *Loom* is the working name. The repository, package id and web address still
> use the original name `grasp`.

## How it works

Every question is generated fresh from two ingredients: the material (the
"corpus") and your own explanation history. There is no question bank — what
was shaky comes back from a different angle, what you got right becomes the
stepping stone to the next connection.

The escape hatch **"Weiß nicht – sag's mir"** ("don't know – tell me") is
always one tap away and never commented on.

## Where the material comes from

There is one input field. What happens depends on what you type:

- **A short intent or question** ("Why did Japan attack Pearl Harbor?") — Loom
  writes a short briefing on it, grounded with Google Search and showing its
  sources. Questions are then drawn from that briefing, not from thin air.
- **A long text** (article, chapter, notes) — that *is* the material; Loom
  titles it and you start right away.
- **A book (EPUB)** — split into chapters along its table of contents. You mark
  how far you have read, and Loom only asks about chapters you have read — one
  chapter per question.
- **No idea yet?** Pick a category and get topic suggestions.

Before a generated topic you choose how to approach it: **read first**, or
**guess blind** — you get a single anchor and reason your way in, then Loom
resolves it starting from your own idea.

## Your data

There is no backend. Everything — topics, books, explanation history, API keys
— stays on your device:

- **Android:** in app storage; book texts as one file per book.
- **Web:** in the browser's storage for the site; book texts in IndexedDB, so
  there is room for a whole library. The app asks the browser for persistent
  storage so it isn't cleared on its own.

Requests only go out to Google (Gemini: questions, briefings, feedback) and
Deepgram (live transcription). Data is not synced between devices.

**Backups:** the menu (⋮) on the home screen has *Alles sichern* (back up
everything) and *Sicherung einspielen* (restore). A backup is a single JSON
file with all topics, book texts and history — **without** your API keys.
Restoring never loses anything: new topics are added, an existing topic is only
replaced if the backup has more history. This is also how you move between
devices or from the Android app to the web app.

## Keys

You need a **Gemini** key (topics, briefings, feedback —
[aistudio.google.com/apikey](https://aistudio.google.com/apikey)) and a
**Deepgram** key (live transcription —
[console.deepgram.com](https://console.deepgram.com)).

## Web app

Live at **https://libaum.github.io/grasp/**. On your phone, open it in Chrome →
menu → *Add to Home screen* / *Install app*, and it runs like a native app.
Updates arrive automatically.

The web build **never** contains keys — anything in the build ends up in the
public JavaScript. Everyone enters their own keys in the app (key icon, top
right); they stay in that browser. The microphone requires HTTPS or localhost.

Every push to `main` builds and deploys via GitHub Pages
(`.github/workflows/deploy-web.yml`). One-time setup: Settings → Pages → Source
→ "GitHub Actions". On a free GitHub plan, Pages requires a public repository.

```bash
flutter run -d chrome            # deliberately without dart-defines
flutter build web --release
```

## Android

```bash
cp dart_defines.example.json dart_defines.json   # add your keys
./install_debug.sh                               # run on a connected device
./install_release.sh                             # install and start a release build
```

`dart_defines.json` is gitignored and baked into the build. Never commit it.

## Development

```bash
flutter analyze
flutter test
SCREENS=1 flutter test test/screens --update-goldens   # render every screen as PNG
```

Architecture notes, product rules and conventions are in
[`CLAUDE.md`](CLAUDE.md) (German); the original concept is in
[`concept.md`](concept.md).
