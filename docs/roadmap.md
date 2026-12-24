# Louie for iPhone roadmap

Follows Graham's playbook (grahamdeno/playbook, version 1.5.0).

## Where things stand (December 24, 2026)

- Item 1, the engine, is merged (PR 2).
- Build 1 is written on the `build-1` branch: import, Songbook, song page, metronome, tuner, guitar recorder, click-delay test. Next: review, a merge go, then a test build go.
- The app ID, the App Store Connect record and the upload keys exist. Nothing has been uploaded.

## Product specifics

- iPhone only, iOS 18 and later. SwiftUI.
- The engine is a Swift package with no screens and no Apple-only code, so its tests run on Linux.
- The backup file format is the web app's.
- **Core flow (regression list):** import a backup, open a song from the Songbook, play it with the page moving, stop, tune a guitar.

## Build order

1. The engine, held to `answers/`.
2. Build 1: import, Songbook, song page, metronome, tuner, guitar recorder, click-delay test.
3. Build 2: Get the song and Apple Music.
4. Build 3: lessons and the game. Waits if build 2 misses 85% on two-chord checks.
5. App Store, a separate go or no-go.

## Decision log

| Date | Decision | Why |
|---|---|---|
| 2026-12-23 | Public repo, no open-source license | Standard GitHub test machines are free for public repos |
| 2026-12-23 | Items 1 to 3 approved | First work toward build 1 |
| 2026-12-23 | Fully native, no web wrapper. Plan approved | TestFlight, and simulator runs that find faults |
| 2026-12-23 | YouTube play-along left out for now | Its player needs a web view |

| 2026-12-24 | Create the app ID and the App Store Connect record | Build 1 was nearly ready |

**Open:** where lyrics come from (before build 2). Which Louie goes to the App Store (before stage 5).

## Items

### 1. The engine reads songs and sound the way Louie does. Story, approved 2026-12-23

As a player, I want the new app to read my songs and hear my guitar the way Louie does now, so that nothing I know changes.

- Given the 734 captured answers from Louie 5.22.5, when the engine is asked the same questions, then every answer matches. Answers measured from sound may differ only by the small amount written in the file.
- Given lyrics with accents or emoji, then each chord stays over the same letter.
- The engine contains no screens and no Apple-only code, so its tests run on GitHub's Linux machines.

### 2. My songs come across safely. Story, approved 2026-12-23

As a player, I want to import my Louie backup, so that I keep my songs and progress.

- Given a backup, when I choose it, then I see the counts of songs, sets and plays before anything is saved.
- Given a library already in the app, when I import, then a copy of it is kept and I can go back to it.
- Given a damaged or unrelated file, then nothing changes and the app says why.
- Given fields the new app doesn't use yet, such as Tour progress, then they are kept and written back out in the next backup.

### 3. The song page moves the way Louie's does. Story, approved 2026-12-23

As a player, I want the page, the lit chord and the beat to stay together, so that I can follow while I play.

- Given a recorded run of the web app's song page on a fixed clock, when the native page plays the same song, then the current line and lit chord match at every step.
- The runs include speed changes, pause and resume, a late clock and sync marks. They are in `answers/page.json`.

### 4. The rest of build 1. Part of the plan approved 2026-12-23

The Songbook, metronome, tuner, guitar recorder and click-delay test, matching the web app's behavior and look.

**Not in build 1, and where it goes:**

- The Songbook's "Can play" and "Almost" filters need lesson progress: build 3.
- "Your playing" (minutes, streaks) is kept from the backup but not added to: build 3. Plays of each song are counted.
- The Tour and Gigs tabs: build 3. They aren't shown until they work.
- The web app's Green Room and Headliner looks open as Dark.
- Playing along with a recording: build 2.
- Set covers are kept in the library and in backups, and not shown yet.
- The recorder's takes and the click-delay test are for testing. Tap the version under Me five times to show them.

**Out of scope for items 1 to 3:** lessons, the game, Get the song and Apple Music.
