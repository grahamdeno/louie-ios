# Louie's frozen answers

What the web app answers today, saved as plain JSON so the native engine can be held to the same answers.

- Made from Louie 5.22.5, commit 1d426db. Each file names its version, the clock and the time zone used.
- `sheets.json` songs and chords, `library.json` backups and saves, `timing.json` page and recording times, `tuner.json` single notes, `hearing.json` strummed chords.
- Each answer is `{ id, fn, args, out }`. Compare exactly, except numbers from sound, which use the file's `tolerance`.
- The recordings the sound answers were made from are in `sound/` (single notes) and `sound/chords/`, copied unchanged from the web app's `tests/audio`.
- Text positions count UTF-16 units, as JavaScript does.
- A real library backup never goes in these files. Songs are made up or public domain.
- `page.json` how the song page moves: 12 runs, looked at every 200 ms, with the layout each run had. Give the native page's movement rules that layout, not its own. Line, chord, section and count-in match exactly; `scrollY` within 2; shares within 0.02.
- In the run with a sync mark far ahead, the lit chord steps back once (chord 7 to chord 6, between 12 s and 14 s). That is what the web app does, not a fault in the file.
- Not covered yet: game rules, tours, and the filter lessons put in front of the microphone.

To make them again: `node capture.mjs <tabs checkout> <louie-lite>/starters.js <output folder>`. Two runs give identical files.

The page runs: `node capture-page.mjs <tabs checkout> <output folder>`. It needs Playwright. Between two runs a `scrollY` can differ by 1 and a share by 0.001; nothing else does.
`page-layout.json` holds the same 12 layouts as `page.json` before they were rounded to a tenth of a point. Rounding alone can move the page by a whole point. The test checks that the two agree.

`move.json` where a dragged chord lands: 159 moves on made-up and public domain lines, from the web app's `moveChordTo`. To make it again: `node capture-move.mjs <tabs checkout> > move.json`.

`lookup.json` Get the song: 599 answers for building a chart, putting it over words, picking a recording's words and reading replies. The words are made up or public domain. To make it again: `TZ=UTC node capture-lookup.mjs <tabs checkout> > lookup.json`.
