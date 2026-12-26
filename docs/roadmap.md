# Louie for iPhone roadmap

Follows Graham's playbook (grahamdeno/playbook, version 1.5.0).

## Where things stand (December 26, 2026)

- Item 1, the engine, is merged (PR 2).
- Build 1 is merged (PR 3) and in internal TestFlight as 1.0 (1001).
- Item 5, the new design, is merged (PR 4) and in internal TestFlight as 1.0 (1002).
- Item 6, Get the song (PR 5), and item 7, Fill the rest (PR 6), are merged and in internal TestFlight as 1.0 (1003).
- Item 8, Play with Apple Music, is being built on `build-apple-music`. Its merge and its test build each need a go.
- Item 9, Tap along, is approved. It is built after item 8 has been tried on a real iPhone.

## Product specifics

- iPhone only, iOS 18 and later. SwiftUI.
- The engine is a Swift package with no screens and no Apple-only code, so its tests run on Linux.
- The backup file format is the web app's.
- **Core flow (regression list):** import a backup, open a song from the Songbook, play it with the page moving, stop, tune a guitar.

## Build order

1. The engine, held to `answers/`.
2. Build 1: import, Songbook, song page, metronome, tuner, guitar recorder, click-delay test.
3. Build 2: the new design (item 5), then Get the song (item 6), then Fill the rest (item 7), then Apple Music and Tap along.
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
| 2026-12-25 | Get the song finds the words and the chords. Chords come through the player's own Anthropic key, as in the web app | Words without chords still leave the harder half to find |
| 2026-12-25 | Fill the rest comes before Apple Music and Tap along | Placing every chord of every verse by hand is slow |
| 2026-12-25 | Items 8 and 9 and their seven screens approved, and MusicKit turned on for the app ID | Playing with the real recording, then placing chords by tapping them |
| 2026-12-25 | Item 8 goes to TestFlight before item 9 is built | Only a real iPhone shows whether Apple Music's clock is steady enough to tap along with |

**Open:** whether Apple's rule 4.5.2 allows moving the page with a chosen recording, and that the Apple Music part never costs money (before stage 5). Which lyrics source the App Store version uses (before stage 5). Which Louie goes to the App Store (before stage 5).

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

### 6. Get the song. Story, approved 2026-12-25

As a player, I want to type a song's name and get its words with the chords over them, so that I can play it without hunting for either.

- Given a name in the Songbook's search, when I tap Get the song, then Louie looks up the words and the chords and shows me the song. Nothing is saved until I tap Add.
- Given the song is found, then each chord sits over the word where the chord sites have it. When they don't say, the chords are spread as a guess and Louie says so. No line of the words is ever left out.
- Given a level (Easy, My level, As recorded), when I change it, then the chords are worked out again for it. If that fails, the level I had comes back.
- Given several recordings, then the studio one closest in length comes first, and I can pick another one's words.
- Given no words are found, then I can add the chords alone or paste the words, and the chords go over them.
- Given no chords are found, or I have no key, then I can still have the words alone, and try for the chords again.
- Given I close the page, then Louie keeps looking, and a bar in the Songbook brings the song back. Another lookup asks before it lets that song go.
- Given I'm offline, the key is wrong or out of credit, or a service is busy, then Louie says which, and my library hasn't changed.
- Given my Anthropic key, then it is checked once at no cost, kept in this phone's keychain, sent only to Anthropic, and never in a backup.

**How it's built:** the rules match the web app's in 599 recorded answers (`answers/lookup.json`). The lyric library sits behind one `LyricsSource`; `Lyrics.source` names it, and with none, players paste their own words. The AI answers only with chords, section names and positions, never lyrics.

**Not here yet:** the cover, the recording and a preview from Apple Music; the measured tempo; lining up songs already in the library; keeping a found song after the app is closed.

**Before the App Store:** settle the lyrics source, and answer App Privacy for what Get the song sends.

### 7. Fill the rest. Story, approved 2026-12-25

As a player, I want to set a chord pattern once and repeat it through the song, so that I don't place every chord by hand.

1. Given one part has chords, when I tap Fill the rest on the Move chords screen, then parts with a similar line count and line length are selected. Others are listed but off.
2. Given Line by line, then each line takes the chords of its matching line. Given Same every line, then one line's chords fill them all.
3. Given different words, then each chord lands on the start of the word nearest the same syllable.
4. Given a part has extra lines, then those stay empty and are marked "No chords yet".
5. Given the preview, then new chords are outlined and nothing is saved until I keep it. I can skip any part, and one Undo takes it all back.
6. Given I later move a chord in a repeated part, then Louie asks "Every verse" or "Just here". Lines changed by hand are never overwritten.
7. The words never change.

Out of scope: AI, Tap along, the web app.

**Saved data:** one new field on a song, `pattern`. It holds the chords of each pattern by syllable, and which parts use it, found by a fingerprint of their words. It holds no lyrics. A song without it is read as before, and a part whose words have changed simply stops following.

**How it guesses:** syllables are counted by rule, so some words count wrong and a chord can land a word away. That is why the preview comes before saving. Mockup: four screens approved with the story.

### 8. Play with Apple Music. Story, approved 2026-12-25

As a player, I want my song page to play the real recording and move with it, so that I can play along with the band.

1. Given a song, when I tap Play with Apple Music, then Louie lists matching recordings with the closest length first. I pick one once.
2. Given a song already linked in the web app, then its recording is found without picking again.
3. Given the recording plays, then the page and the lit chord follow the recording's own clock. Pause, skipping, and a phone call never leave them apart.
4. Given lyrics with line times in the lyric library for that recording, then each line lights when it is sung. Without them, the page moves at an even pace through the recording.
5. Given I'm offline, signed out, without a subscription, or the song isn't in Apple Music, then Louie says which, and the song still plays with Louie's own beat.
6. Given I play with the recording, then Louie's beat is off and Louie doesn't listen or judge.
7. Given a backup, then it holds the link and the line times, never any music.

**How it's built:** the app knows Apple Music only through `MusicBox`. The simulator can't play Apple Music, so tests use a stand-in that starts late, moves in steps and jumps. Playing through Apple Music itself can only be checked on a real iPhone. `RecordingClock` steadies the player's clock, as the web app does.

**Choices made while building:** there is no count-in over a recording. A song practiced slower than full speed plays to Louie's beat. The song's buttons stay as they were, with Recording in place of the length.

**Saved data:** the web app's own fields (`listen`, `timed`, `syncs`, `backing`), with two additions. `timed.k` is a fingerprint of the words by row, so moving a chord doesn't lose the times. `listenWas` keeps a link to another service that a recording replaced.

**What leaves the phone:** the song's name goes to Apple when a recording is looked up, and to the lyric library once per linked song for its line times.

**For testing:** Me, For testing, Apple Music timing measures how steady the clock is, whether a song can play at 75%, and how late taps land.

### 9. Tap along. Story, approved 2026-12-25

As a player, I want to tap each chord as I hear it change, so that the chords land on the right words without dragging them one by one.

1. Given the recording plays, then the line being sung is large, the word being sung is lit, and the song's chords are big buttons at the bottom.
2. Given I tap a chord, then it lands on the word being sung, allowing for the moment it takes to react.
3. Given a song without line times, then I first tap as each line starts, once per song.
4. Given I make a mistake, then Back one line rewinds the recording and clears that line's new chords.
5. Given I stop, then I see the new chords outlined, can slide them, and nothing is saved until I keep them. One Undo takes it all back.
6. Given I tapped only one verse, then Fill the rest offers the others.
7. Given lines I didn't reach, then their old chords stay. The words never change.
8. Given VoiceOver or large text, then the chord buttons stay large and work. Every tap can also be fixed afterward.

**Out of scope for 8 and 9:** YouTube, finding chords by listening to the music, playlists, saving or recording the music, a promise that a recording can play slower, and lessons.
