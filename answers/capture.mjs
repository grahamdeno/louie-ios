// Captures the web app's answers so the native engine can be held to them.
//   node capture.mjs <tabs checkout> <starters.js from louie-lite> <output folder>
// Every case is { id, fn, args, out }. Numbers from sound are compared within the file's "tolerance"; all else exactly.
// Only made-up songs, public-domain songs and guitar recordings go in: never a real backup.
import fs from "node:fs";
import path from "node:path";
import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";

const [tabs, starters, outDir] = process.argv.slice(2);
if (!outDir) { console.error("usage: node capture.mjs <tabs> <starters.js> <output folder>"); process.exit(2); }
process.env.TZ = "America/New_York"; /* days are cut at local midnight */

const NOW = Date.parse("2026-12-20T15:00:00Z");
const RealDate = Date;
globalThis.Date = class extends RealDate { constructor(...a) { super(...(a.length ? a : [NOW])); } static now() { return NOW; } };
let seed = 1;
Math.random = () => (seed = seed * 16807 % 2147483647) / 2147483647;
globalThis.localStorage = { s: {}, getItem(k) { return this.s[k] ?? null; }, setItem(k, v) { this.s[k] = String(v); }, removeItem(k) { delete this.s[k]; } };

const load = f => import(pathToFileURL(path.resolve(f)).href);
const C = await load(path.join(tabs, "core.js"));
const { wav, frames } = await load(path.join(tabs, "tools/hearing/measure.mjs"));
const { STARTERS } = await load(starters);
const commit = execFileSync("git", ["-C", tabs, "rev-parse", "HEAD"], { encoding: "utf8" }).trim();

/* plain JSON; a value JSON can't hold stops the run instead of turning into null */
const plain = (v, at = "out") => {
  if (v === undefined) return null;
  if (typeof v === "number") { if (!Number.isFinite(v)) throw new Error(`${at} is ${v}`); return v; }
  if (v instanceof Set) return plain([...v], at);
  if (v instanceof Map) return plain([...v], at);
  if (ArrayBuffer.isView(v)) return plain([...v], at);
  if (Array.isArray(v)) return v.map((x, i) => plain(x, `${at}[${i}]`));
  if (v && typeof v === "object") return Object.fromEntries(Object.entries(v).filter(([, x]) => x !== undefined).map(([k, x]) => [k, plain(x, `${at}.${k}`)]));
  if (typeof v === "function") throw new Error(`${at} is a function`);
  return v;
};
let cases = [];
const add = (fn, args, id) => {
  const f = C[fn];
  if (typeof f !== "function") throw new Error(`core.js has no ${fn}`);
  const given = structuredClone(args);
  cases.push({ id: id || `${fn} ${cases.length + 1}`, fn, args: plain(given, "args"), out: plain(f(...args), fn) });
};
const written = [];
const save = (name, about, extra = {}) => {
  const ids = new Set(cases.map(c => c.id));
  if (ids.size !== cases.length) throw new Error(`${name}: two cases share an id`);
  fs.writeFileSync(path.join(outDir, name), JSON.stringify({ web: C.VERSION, commit, now: NOW, zone: process.env.TZ, about, ...extra, cases }) + "\n");
  written.push([name, cases.length]);
  cases = [];
};
fs.mkdirSync(outDir, { recursive: true });

// ---------- The songs ----------
const MADE_UP = {
  "inline chords": "[Verse 1]\n[G]Lantern on the [C]water, [D]lantern on the [G]pier\n[Em]Every boat is [C]sleeping when the [D]morning's [G]near",
  "header and capo": "The Paper Boat\nby Nobody Real\nCapo 2\nTuning: Drop D\n\n[Intro]\nD  A  Bm  G\n\n[Chorus]\nD            A\nFold it once and fold it twice\nBm        G\nSet it on the stream",
  "lead chords, wide gap, repeats": "Verse 1:\n    F Am G\n            Down the hall a kettle sings\nC-G          Am       F\nOne more cup     and then the rain\n\nChorus x2\n(hold) C   G/B   Am7   Fmaj7\nStay a while, stay a while",
  "tab": "[Riff]\ne|-----0-----|\nB|---1---1---|\nG|-0-------0-|\nD|-----------|\nA|-3---------|\nE|-----------|\n\nAm   E7\nLow light, slow hands",
  "words only": "No chords in this one\nJust two lines",
  "flats and sharps": "[Bridge]\nBb       Eb     F7sus4   Gm\nEvery window has a name\nF#m     C#      B       E\nEvery door the same",
  "windows line ends, tabs": "G\tD\r\nTwo words\tapart\r\n\r\n\r\nEm\r\nLast line\r\n",
  "chords over gaps of three and four spaces": "C    G\nSoft   rain\n\nC    G\nSoft    rain",
  "accents and emoji before a chord": "G         C       D\nCafé 🎸 über the naïve moon\n[Am]Señor 🌙 [F]sleeps",
  "empty": ""
};
const songs = [...STARTERS.map(s => [s.title, s.body]), ...Object.entries(MADE_UP)];

// ---------- 1. Chords and sheets ----------
const NAMES = ["C", "G", "D", "A", "E", "Am", "Em", "Dm", "F", "Bm", "Bb", "F#m", "C#", "Ab", "G7", "Cmaj7", "D6/9", "Asus2", "A7sus4", "Fmaj7", "Cadd9", "G/B", "D/F#", "Bm7b5", "Edim", "Caug", "E7#9", "N.C.", "H", "Am7", "Verse", "", "I", "Ab/C", "Gsus4", "B7"];
for (const n of NAMES) {
  add("isChord", [n], `isChord "${n}"`);
  if (C.isChord(n)) {
    for (const steps of [-5, -1, 1, 2, 6]) for (const flats of [false, true]) add("transposeChord", [n, steps, flats], `transpose ${n} by ${steps}${flats ? " flats" : ""}`);
    add("chordShape", [n], `shape ${n}`);
    add("chordNotes", [n], `notes ${n}`);
  }
}
for (const [name, body] of songs) {
  add("detectPaste", [body], `paste: ${name}`);
  add("guessKey", [body], `key: ${name}`);
  add("looksLikeTab", [body], `is tab: ${name}`);
  add("bodyCapo", [body], `capo: ${name}`);
  add("detectTuning", [body], `tuning: ${name}`);
  add("chordsUsed", [body], `chords used: ${name}`);
  add("sheetChords", [body], `sheet chords: ${name}`);
  add("chordModel", [body], `model: ${name}`);
  for (const steps of [0, 2, -3]) add("parseBlocks", [body, steps, C.prefersFlats(C.guessKey(body) || "C", steps)], `sheet moved ${steps}: ${name}`);
}
save("sheets.json", "Reading, moving and naming chords, and turning a song sheet into lines");

// ---------- 2. Saved data ----------
const day = n => C.dayKey(NOW - n * C.DAY);
const song = (i, more = {}) => ({ id: `s${i}`, title: `Made-up Song ${i}`, artist: "Nobody Real", body: songs[i % songs.length][1] || "C\nLa", created: "2026-10-01T12:00:00.000Z", ...more });
const now5 = { songs: [song(0, { size: 0.5, favorite: true, playLog: { total: 9, last: NOW - C.DAY, days: { [day(1)]: 2, [day(3)]: 1, [day(80)]: 6 } } }), song(1, { bpm: 92, syncs: [[0.2, 30], [0.6, 95]], status: "learning" })],
  sets: [{ id: "x1", name: "Porch night", songIds: ["s0", "s1"], when: "2026-12-31T19:00" }], trash: [{ type: "song", item: song(2), deletedAt: "2026-12-10T12:00:00.000Z" }], settings: { v: 6, theme: "dark", capo: true, playerName: "Pat" }, sizes: 2 };
const BACKUPS = {
  "today's shape": now5,
  "oldest shape: plays as times, words under tab": { songs: [{ id: 7, title: "", tab: "G\nOld words", plays: [NOW - C.DAY, NOW - 2 * C.DAY, "x"] }], settings: { v: 1, diagrams: true, focus: "off" } },
  "before 5.3.2: size 1 becomes half": { songs: [song(3, { size: 1 }), song(4, { size: 1.2 })], sets: [], settings: { v: 6 } },
  "wrong types everywhere": { songs: [song(5, { bpm: "fast", transpose: 99, size: 9, duration: 2, listen: { url: "http://not-secure.example" }, art: "http://x", loop: { a: 1 }, syncs: "no", spots: "odd" }), { title: "no id" }, { id: "nobody" }, null, song(5)], sets: [{ id: "x", songIds: "s5" }, { name: "no id" }], trash: [{ type: "note" }], settings: { theme: 4, capo: "yes", v: 6 } },
  "retired looks and trumpet": { songs: [song(6, { tpMel: [1], playAs: "gig", recRate: 0.75 })], settings: { theme: "headliner", v: 6, stage: true } },
  "covers: kept, unknown set, bad picture": { ...now5, covers: { x1: "data:image/png;base64,iVBORw0KGgo=", nope: "data:image/png;base64,AAAA", x2: "javascript:1" } },
  "progress is carried": { ...now5, journal: { v: 1, since: day(30), seeded: day(30), secs: 5400, chords: { G: { n: 12, first: day(30) }, C: { n: 8, first: day(28) } }, changes: { "C|G": 20 }, keys: { G: 9 }, months: { "2026-12": { plays: 9, secs: 5400, bpm: 720, bpmN: 9 } }, week: Array(168).fill(0), best: 4, firsts: [], tune: { n: 1, checked: [1, 1, 1, 1, 1, 1], drift: [0, 1, 0, 0, 0, 0] } }, gig: { shows: 3, fans: 60, best: {} }, merch: { spent: 0, own: ["louie-pink"], has: [], tips: 140 }, me: { genre: "folk", who: "w", lefty: true, hat: "x" }, fromTheFuture: { keep: 1 } },
  "not a backup": { hello: 1 },
  "songs is not a list": { songs: {} }
};
for (const [name, b] of Object.entries(BACKUPS)) add("cleanImport", [structuredClone(b)], `import: ${name}`);
for (const [name, b] of Object.entries(BACKUPS)) { const r = C.cleanImport(structuredClone(b)); if (r) add("cleanImport", [C.backupOf(r.data, { covers: r.covers })], `backup and back: ${name}`); }
for (const [name, main, copy] of [["both, database newer", { json: JSON.stringify(now5), at: "2026-12-20T10:00:00Z" }, C.withSavedAt(JSON.stringify({ songs: [song(8)] }), "2026-12-19T10:00:00Z")], ["database broken", { json: "{", at: "2026-12-20T10:00:00Z" }, C.withSavedAt(JSON.stringify({ songs: [song(8)] }), "2026-12-19T10:00:00Z")], ["nothing saved", null, null]]) add("pickLibrary", [main, copy], `open: ${name}`);
add("streakOf", [now5.songs, NOW], "streak: played yesterday, not two days ago");
add("compactPlays", [[NOW - 59 * C.DAY, NOW - 60 * C.DAY, NOW - 61 * C.DAY, NOW - 75 * C.DAY, NOW], undefined, NOW], "play history: days past 60 are dropped, the total stays");
add("playsThisWeek", [now5.songs[0], NOW], "plays this week");
save("library.json", "Checking a backup, upgrading old saves, and choosing which saved copy to open");

// ---------- 3. Time in a song ----------
const marks = [[0.2, 30], [0.5, 80], [0.8, 150]];
for (const w of [0, 0.1, 0.2, 0.35, 0.5, 0.79, 1, -1, 2]) add("syncSeconds", [marks, w, 200], `place ${w} to seconds`);
for (const s of [0, 15, 30, 55, 80, 149, 200, 260]) add("syncWhere", [marks, s, 200], `second ${s} to place`);
for (const [n, w, s] of [["new", 0.65, 110], ["close to one", 0.505, 83], ["would cross one", 0.3, 120], ["too near the end", 0.995, 190]]) add("addSync", [marks, w, s, 200], `sync mark: ${n}`);
add("addSync", [marks, 0.53, 85, 200], "sync mark: five seconds after another");
add("mergeSyncs", [[[0.1, 12], [0.21, 31], [0.4, 60], [0.7, 120]], marks], "line times with your marks on top");
for (const [n, m] of Object.entries({ tap: { y0: 100, y1: 105, musicY: 100, screen: 800 }, nudge: { y0: 100, y1: 160, musicY: 110, screen: 800 }, jump: { y0: 100, y1: 900, musicY: 110, screen: 800 } })) add("handMove", [m], `hand on the page: ${n}`);
for (const [n, t] of Object.entries({ "120 steady": [0, 500, 1000, 1500, 2000], uneven: [0, 480, 1010, 1490, 2030], "one tap": [0], "long pause": [0, 500, 1000, 9000, 9500] })) add("tapTempo", [t], `tap tempo: ${n}`);
for (const [late, spb] of [[0, 0.5], [0.03, 0.5], [0.05, 0.5], [1.2, 0.5], [3, 0.75]]) add("beatsLate", [late, spb], `beats to skip: ${late} s late at ${spb}`);
add("parseLrc", ["[ti:Made up]\n[00:01.50]Lantern on the water\n[00:06.20]Every boat is sleeping\n[01:02.00]\nno time here"], "synced lyrics");
for (const c of [{ end: 0.95, cover: 0.9, ms: 150000, expectedMs: 200000 }, { end: 0.95, cover: 0.3, ms: 150000, expectedMs: 200000 }, { end: 1, cover: 0.9, ms: 20000, expectedMs: 200000 }]) add("playCredited", [c], `does it count as a play: ${JSON.stringify(c)}`);
save("timing.json", "Moving between the page and the recording, tempo, late beats, and what counts as a play");

// ---------- 4. Tuner ----------
const TOL = { hz: 0.05, cents: 0.2, share: 0.001 };
const tone = (hz, rate = 48000, n = 4096) => Float32Array.from({ length: n }, (_, i) => 0.2 * Math.sin(2 * Math.PI * hz * i / rate) + 0.1 * Math.sin(4 * Math.PI * hz * i / rate) + 0.05 * Math.sin(6 * Math.PI * hz * i / rate));
for (const hz of [73.42, 82.41, 110, 146.83, 196, 246.94, 329.63, 440, 81.5, 112.3]) cases.push({ id: `made tone ${hz}`, fn: "detectPitch", args: { tone: hz, rate: 48000, samples: 4096, partials: [0.2, 0.1, 0.05] }, out: C.detectPitch(tone(hz), 48000) });
cases.push({ id: "silence", fn: "detectPitch", args: { tone: 0, rate: 48000, samples: 4096, partials: [0, 0, 0] }, out: C.detectPitch(new Float32Array(4096), 48000) });
const pitchDir = path.join(tabs, "tests/audio");
for (const f of fs.readdirSync(pitchDir).filter(f => f.endsWith(".wav")).sort()) {
  const { x, sr } = wav(path.join(pitchDir, f)), reads = [];
  for (let i = 0; i + 4096 <= x.length; i += Math.round(sr / 10)) reads.push([i, C.detectPitch(x.subarray(i, i + 4096), sr, 0.002, 0.4)]);
  cases.push({ id: `recording ${f}`, fn: "detectPitch", args: { file: f, rate: sr, samples: 4096, minRms: 0.002, clarity: 0.4 }, out: reads });
}
for (const hz of [82.41, 80, 108, 147, 200, 329.63]) { add("nearestNote", [hz], `nearest note ${hz}`); for (const t of ["standard", "dropd"]) add("nearestString", [hz, t], `nearest string ${hz} ${t}`); }
for (const c of [0, 2, -3, 4.9, 5.1, -20, 60, -80]) { add("tuneAdvice", [c], `advice at ${c} cents`); add("meterPos", [c], `needle at ${c} cents`); }
save("tuner.json", "Naming a single note from sound", { tolerance: TOL });

// ---------- 5. Hearing chords ----------
const SIX = ["Am", "C", "D", "Em", "F", "G"], chordDir = path.join(tabs, "tests/audio/chords");
const r6 = v => v == null ? null : Math.round(v * 1e6) / 1e6;
for (const f of fs.readdirSync(chordDir).filter(f => f.endsWith(".wav")).sort()) {
  const { x, sr } = wav(path.join(chordDir, f)), me = f.split("_")[0], fr = frames(x, sr);
  const right = fr.filter(c => C.strumFit(c, me) >= C.CHORD_FIT && C.chordLeadOver(c, me, SIX).lead > 0).length;
  cases.push({ id: `recording ${f}`, fn: "chroma, strumFit, chordLeadOver", args: { file: f, rate: sr, window: 16384, hopSeconds: 0.05, chord: me, among: SIX },
    out: { readings: fr.length, right, every10th: fr.filter((_, i) => i % 10 === 0).map(c => ({ chroma: [...c].map(r6), fit: Object.fromEntries(SIX.map(n => [n, r6(C.strumFit(c, n))])) })) } });
}
/* made-up sound levels, one per note from C: how loud the D has to be before C is heard as Cadd9 */
for (const d of [0.02, 0.08, 0.11, 0.13, 0.16, 0.25]) {
  const rest = 1 - d, chroma = [rest * 0.4, 0, d, 0, rest * 0.3, 0, 0, rest * 0.3, 0, 0, 0, 0];
  for (const [me, rival] of [["C", "Cadd9"], ["Cadd9", "C"]]) add("chordLead", [chroma, me, rival], `${me} or ${rival} with the D at ${d}`);
}
for (const third of [0, 0.02, 0.05, 0.11]) add("chordLead", [[0, third, 0, 0, 0.45 - third / 2, 0, 0, 0, 0, 0.55 - third / 2, 0, 0], "A", "Am"], `A or Am with the C# at ${third}`);
save("hearing.json", "Naming a strummed chord from sound. Made without the 1.5 kHz filter the lessons put in front of the microphone", { tolerance: TOL, passMark: C.CHORD_FIT });

console.log(`Louie ${C.VERSION} (${commit.slice(0, 7)})`);
for (const [n, c] of written) console.log(`${n}: ${c} answers, ${Math.round(fs.statSync(path.join(outDir, n)).size / 1024)} KB`);
