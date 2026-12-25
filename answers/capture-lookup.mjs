// Records how the web app turns a chord chart and lyrics into a sheet. Usage: node answers/capture-lookup.mjs <path to the tabs repo> > answers/lookup.json
// The words are made up or in the public domain.
import { pathToFileURL } from "node:url";
import { resolve } from "node:path";
const at = f => import(pathToFileURL(resolve(process.argv[2], f)));
const c = await at("core.js");
const { parseJSON } = await at("aihelp.js");
const now = 1766000000000;
let seed = 7;
const rnd = () => (seed = (seed * 48271) % 2147483647) / 2147483647, pick = a => a[Math.floor(rnd() * a.length)], some = (n, f) => Array.from({ length: n }, f);
const cases = [];
const keep = (fn, args, run) => { let out; try { out = run(); } catch { out = null; } cases.push({ fn, args, out: out === undefined ? null : out }); return out; };

const chords = ["G", "C", "D", "Em", "Am", "F", "D/F#", "Cmaj7", "Bm", "A7", "Bb", "Fmaj7", "Dsus4", "F#m7b5"];
const names = ["Intro", "verse 1", "Verse", "Pre-Chorus", "prechorus", "Chorus", "chorus 2", "Bridge", "Solo", "Outro", "Riff", "Wild part", ""];
const chart = () => ({ found: true, capo: pick([0, 2, "3", 12, "none", null]), strum: pick(["", "D-DU-UDU", "dxuxdxux ", "Fingerpicked: thumb, 1 2 3 (slow)", "down up", null]),
  sections: some(1 + Math.floor(rnd() * 6), () => ({ name: pick(names), chords: some(Math.floor(rnd() * 11), () => pick([...chords, "|", "H", "N.C."])).join(pick([" ", " | ", ", "])), repeat: pick([1, 2, 4, 20, "2", 0, null]) })) });
const lyrics = [
  "I come from Alabama\nwith my banjo on my knee\n\nOh, Susanna\noh, don't you cry for me\n\nI had a dream the other night\nwhen everything was still\n\nOh, Susanna\noh, don't you cry for me",
  "[Verse 1]\r\nFrom this valley they say you are going\r\nWe will miss your bright eyes\r\n\r\n[Chorus x2]\r\nCome and sit by my side\r\nDo not hasten to bid me adieu",
  "Caf\u00e9 \ud83c\udfb8 r\u00edo\n  Grande  y   lento\nla\n\nChorus:\nOne\nTwo words\n\n(Bridge 2)\nThe lamp is low\nthe boats are in\nthe gulls are calling\n\n[Verse: second]\nand home\nwe go",
  "One line only", "", "\n\n[Chorus]\n\n"];
const charts = some(70, () => { const j = chart(); return keep("buildChart", [j], () => c.buildChart(j)); });
for (const b of charts) for (const l of [pick(lyrics), pick(lyrics)]) {
  const m = keep("mergeWords", [b, l], () => c.mergeWords(b, l));
  if (m && rnd() < 0.5) { keep("chartOfSheet", [m], () => c.chartOfSheet(m)); keep("lyricsOfSheet", [m], () => c.lyricsOfSheet(m)); }
  const num = c.numberLyrics(l), used = c.chordsUsed(b);
  if (rnd() < 0.2) keep("numberLyrics", [l], () => num.prompt);
  const n = num.lines.length, s = num.stanzas.length;
  const j = { found: pick([true, true, true, true, undefined, false]), confidence: pick(["high", "low", "sure"]),
    lines: some(n + 2, (_, i) => ({ n: pick([i + 1, i + 1, i + 1, String(i + 1), i]), c: some(Math.floor(rnd() * 5), () => [pick([0, 1, 2, 3, 9, -1, "2", 1.7, null]), pick([...used, ...used, pick(chords), "nope"])]) })),
    sheet: some(s + 2, (_, i) => rnd() < 0.7 ? { section: pick(["Verse", "Chorus", "[Verse 1]", ""]), stanza: pick([i + 1, i + 1, 1]), ...(rnd() < 0.3 ? { from: 1 + Math.floor(rnd() * n), to: 1 + Math.floor(rnd() * n) } : {}) } : { section: pick(["Intro", "Solo", ""]), chords: some(3, () => pick(chords)).join(" "), repeat: pick([1, 2, 9, undefined]) }) };
  const asked = JSON.parse(JSON.stringify(j));
  keep("placed", [b, l, asked], () => { const p = c.cleanPlaced(asked, num, new Set(used)); return p ? c.placedSheet(b, l, p) : null; });
}
for (const b of ["[Verse]\nG\nla la\nho ho\n\n[Chorus]\nla la\nho ho\n\n[Chorus]\nnew one\nold one", "[Chorus]\na b\nc d\n\n[Verse]\nA b!\nc, d\n\n[Chorus]\nlone\nwords", "no names"]) keep("nameRepeats", [b], () => c.nameRepeats(b));
for (const t of ["Lantern (Remastered 2011)", "Lantern - 2009 Remaster", "Lantern [Live] feat. Nobody", "River - Live at the Pier", "Two - Part Song", "Up ft. A & B", ""]) keep("plainTitle", [t], () => c.plainTitle(t));
for (const a of ["Harbour Band & Friends", "Harbour Band and Friends", "A feat. B", "Sandy", "Maxx x Miss", "One, Two", "With Us", ""]) keep("firstArtist", [a], () => c.firstArtist(a));
const version = i => ({ id: i, trackName: pick(["Lantern", "Lantern (Live)", "L\u00e1ntern", "Lantern Song", "Other", "Lantern Karaoke"]), artistName: pick(["Harbour Band", "Harbour Band & Friends", "Someone", ""]), albumName: pick(["Pier", "Pier (Deluxe)", "Live at the Pier", "Demo tapes", ""]), duration: pick([180, 181, 183.4, 200, 240, 0]), plainLyrics: pick(["la la", "la la", " "]), syncedLyrics: pick(["", "[00:01.00] la"]) });
for (let k = 0; k < 60; k++) {
  const list = some(Math.floor(rnd() * 12), (_, i) => version(i)), q = { title: pick(["Lantern", "lantern harbour", "Lantern (Live)", ""]), artist: pick(["Harbour Band", "harbour band and friends", ""]), duration: pick([0, 181, 240, 500]) };
  keep("pickVersions", [list, q], () => c.pickVersions(list, q).map(x => x.id));
}
const J = '{"found": true, "a": "{ not a brace \\" }"}';
for (const t of [J, "Here it is:\n```json\n" + J + "\n```\nDone", "a { stray " + J, '{"a": [1, 2, ], }', "nothing", '{"cut": "sho', '{"\u00e9": "\ud83c\udfb8"} tail }', "[1]"]) keep("parseJSON", [t], () => parseJSON(t));
for (let k = 0; k < 30; k++) {
  const songs = some(1 + Math.floor(rnd() * 6), (_, i) => ({ id: "s" + i, title: "Song " + i, body: pick([charts[k], c.mergeWords(charts[k + 1] || "", lyrics[0]) || "[G]la [D]la [G]la [Em]la"]), status: pick(["got", "learning", "solid", undefined]), transpose: pick([0, 0, 2, -3]), capoOff: pick([false, true]), format: pick(["chords", "chords", "tab"]), playLog: { total: 3, last: 1, days: pick([{}, { "2025-12-17": 3 }, { "2025-12-16": 30 }, { "2025-11-01": 9 }]) } }));
  const asked = JSON.parse(JSON.stringify(songs));
  keep("playerLevel", [asked], () => c.playerLevel(asked, now));
}
process.stdout.write(JSON.stringify({ now, zone: "UTC", cases: cases.map((x, i) => ({ id: `${x.fn}-${i + 1}`, ...x })) }).replaceAll('{"id":', '\n{"id":') + "\n");
