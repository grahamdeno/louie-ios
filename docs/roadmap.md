# Louie for iPhone roadmap

Follows Graham's playbook (grahamdeno/playbook, version 1.5.0).

## Where things stand (December 24, 2026)

- Item 1, the engine, is merged (PR 2).
- Build 1 is merged (PR 3) and in internal TestFlight as 1.0 (1001).
- Item 5, the new design, is being built on `build-2-design` with Xcode 27. Next: tests, pictures, review, a merge go, then a test build go.

## Product specifics

- iPhone only, iOS 18 and later. SwiftUI.
- The engine is a Swift package with no screens and no Apple-only code, so its tests run on Linux.
- The backup file format is the web app's.
- **Core flow (regression list):** import a backup, open a song from the Songbook, play it with the page moving, stop, tune a guitar.

## Build order

1. The engine, held to `answers/`.
2. Build 1: import, Songbook, song page, metronome, tuner, guitar recorder, click-delay test.
3. Build 2: the new design (item 5). Then Get the song, Apple Music and Tap along.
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
| 2026-12-24 | Build with Xcode 27, and design for the Apple Design Awards | The first build worked but looked plain |
| 2026-12-24 | The new design, approved from an art board | The first build worked but looked plain |
| 2026-12-24 | Louie appears only to celebrate, for now | The song page comes first |
| 2026-12-24 | No large chord above the words, though the art board had one | It took room from the words. The chord to hold is marked over its line instead |
| 2026-12-24 | The list of fonts leaves the Me screen | The font license asks for its text inside the app, not on a screen |
| 2026-12-24 | Get the song looks lyrics up on LRCLIB in TestFlight builds, behind one replaceable source, with pasting your own beside it | Graham is the only user now. The source is settled before any App Store submission |

**Open:** which lyrics source the App Store version uses (before stage 5). Which Louie goes to the App Store (before stage 5).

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

### 5. The new design. Story, approved 2026-12-24

As a player, I want the words to fill the page with the chord to hold marked over them, so that my hands are ready and my eyes stay on the words.

- Given a song with chords, when it plays, then the words have the whole screen, and the chord to hold is filled and outlined in its place over the line being sung. The next line shows its chords too.
- Given a song is paused, when it plays again, then it carries on from the same words.
- Given nobody touches the screen for three seconds, when a song plays, then the controls fade away. A tap pauses and brings them back. They stay with VoiceOver or Switch Control on, and while practicing a part.
- Given a song is played to its end, then Louie celebrates, with the next song one tap away.
- Given all six strings are in tune, then Louie celebrates. He appears nowhere else.
- Given the Songbook opens, then the last song is one tap from playing.
- Given two fingers on the song page, when they pinch, then the words go from 50% to 160%, the words under the fingers stay there, and the song keeps its size. Tools does the same.
- Given a chord is held and slid, then it shows in a large tile above the finger with the word it will land on, and it lands on a whole word. The words never change. Undo puts it back. VoiceOver moves it with a swipe up or down.
- Given the Me page, then it shows the plays of the last seven days, and never says what was missed.

**Out of scope:** Tap along with Apple Music, recording yourself as a player's feature, an iPad layout.
