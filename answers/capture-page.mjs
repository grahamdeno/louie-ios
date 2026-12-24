// Records how the web song page moves, on a clock the script steps itself.
// node capture-page.mjs <tabs checkout> <output folder>
import fs from "node:fs";
import path from "node:path";
import http from "node:http";
import { execFileSync } from "node:child_process";
import { createRequire } from "node:module";
const [tabs, outDir] = process.argv.slice(2);
if (!outDir) { console.error("usage: node capture-page.mjs <tabs checkout> <output folder>"); process.exit(2); }
const { chromium } = createRequire(import.meta.url)("playwright");
const root = path.resolve(tabs), STEP = 200;
const TYPES = { ".html": "text/html", ".js": "text/javascript", ".css": "text/css", ".json": "application/json", ".webmanifest": "application/manifest+json", ".svg": "image/svg+xml", ".woff2": "font/woff2" };
const server = http.createServer((q, r) => {
  const p = decodeURIComponent(new URL(q.url, "http://x").pathname), f = path.join(root, p === "/" ? "index.html" : p);
  if (!f.startsWith(root + path.sep) || !fs.existsSync(f) || fs.statSync(f).isDirectory()) { r.writeHead(404); return r.end(); }
  r.writeHead(200, { "content-type": TYPES[path.extname(f)] || "application/octet-stream" }); fs.createReadStream(f).pipe(r);
});
await new Promise(ok => server.listen(0, "127.0.0.1", ok));
const base = `http://127.0.0.1:${server.address().port}/`;

/* made-up words */
const WORDS = ["I walked along the harbour in the grey of the morning", "When the boats came in and the gulls were calling", "It seemed the perfect time to leave the town behind me", "With the lamps still burning in the upstairs windows", "Your voice is a lantern in the window", "Your hands are a map of the shore", "I followed the light to the end of the pier", "And I never went looking for more"];
const CH = [["Am", "F"], ["C", "G"], ["Fmaj7", "Am"], ["G", "C"], ["Am", "F"], ["C", "G"], ["Am", "F"], ["G", "G"]];
const rows = (a, b) => WORDS.slice(a, b).map((w, i) => `${CH[a + i][0].padEnd(24)}${CH[a + i][1]}\n${w}`).join("\n");
const BODY = `[Verse]\n${rows(0, 4)}\n\n[Chorus]\n${rows(4, 8)}`;
const song = o => ({ id: "s", title: "Lantern", artist: "Harbour Band", key: "Am", format: "chords", size: 1, duration: 30, bpm: 90, body: BODY, ...o });
const LRC = WORDS.map((w, k) => `[00:${String(1 + k * 4).padStart(2, "0")}.00] ${w}`).join("\n");
const recorded = { duration: 40, listen: { url: "https://music.apple.com/us/album/x/123?i=456", length: 40 } };

const CASES = [
  { id: "timer, no count-in", song: song(), run: 36000 },
  { id: "timer, one bar of count-in at 90", song: song(), countIn: true, run: 10000 },
  { id: "timer, three beats of count-in at 120", song: song({ beats: 3, bpm: 120 }), countIn: true, run: 6000 },
  { id: "timer, pause at 6 s and play again", song: song(), run: 14000, acts: { 6000: "tapPlay", 8000: "tapPlay" } },
  { id: "timer, a hand moves the page 150 on at 5 s", song: song(), fine: true, run: 12000, acts: { 5000: ["wheel", 150] } },
  { id: "timer, larger text", song: song({ size: 1.4 }), run: 12000 },
  { id: "practice, lines 2 to 4 around", song: song({ practice: { on: true }, loop: { a: 1, b: 3 } }), fine: true, run: 20000 },
  { id: "practice at 70% speed", song: song({ practice: { on: true, rate: 0.7 } }), run: 14000 },
  { id: "recording, lyric times", song: song(recorded), music: true, run: 34000 },
  { id: "recording, a sync mark far ahead of the lyric times", song: song({ ...recorded, syncs: [[0.5, 9]] }), music: true, run: 16000 },
  { id: "recording, stalls for 2 s at 8 s", song: song(recorded), music: true, run: 16000, acts: { 8000: ["stall", true], 10000: ["stall", false] } },
  { id: "recording, jumps from 8 s to 20 s", song: song(recorded), music: true, run: 14000, acts: { 8000: ["seek", 20] } },
];
const FAKE = `{ let t0 = 0, at = 0, on = false, held = false; const now = () => performance.now();
  const place = () => on && !held ? at + (now() - t0) / 1000 : at;
  window.mkMusic = { isAuthorized: true, storefrontId: "us", playbackRate: 1, get isPlaying() { return on; }, get currentPlaybackTime() { return place(); },
    setQueue: async () => {}, play: async () => { t0 = now(); on = true; }, pause() { at = place(); on = false; }, stop() { on = false; },
    seekToTime: async s => { at = s; t0 = now(); }, hold(h) { at = place(); t0 = now(); held = h; },
    addEventListener() {}, removeEventListener() {}, api: { music: async () => ({ data: { data: [] } }) } };
  window.MusicKit = { configure: async () => {}, getInstance: () => window.mkMusic, PlaybackStates: {} };
  document.dispatchEvent(new Event("musickitloaded")); }`;
const tips = Object.fromEntries(["library", "song", "edit", "add", "map", "pause", "chord", "play", "line", "tap", "speed", "tools", "swipe", "metro"].map(k => [k, true]));
const real = ms => new Promise(ok => setTimeout(ok, ms));
const r1 = n => n == null ? null : Math.round(n * 10) / 10, r3 = n => Math.round(n * 1000) / 1000;

const browser = await chromium.launch();
async function record(c) {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 1, serviceWorkers: "block", hasTouch: true, reducedMotion: "reduce", timezoneId: "America/New_York" });
  const page = await ctx.newPage(), errors = [];
  page.on("pageerror", e => errors.push(String(e)));
  await page.clock.install({ time: new Date("2026-12-20T15:00:00Z") });
  await page.route(u => !u.href.startsWith(base), r => {
    const u = r.request().url(), head = { "access-control-allow-origin": "*" };
    if (/js-cdn\.music\.apple\.com/.test(u)) return r.fulfill({ contentType: "text/javascript", body: FAKE });
    if (/lrclib\.net/.test(u) && c.music) return r.fulfill({ contentType: "application/json", headers: head, body: JSON.stringify({ id: 1, duration: 40, syncedLyrics: LRC }) });
    if (/workers\.dev/.test(u) && c.music) return r.fulfill({ contentType: "application/json", headers: head, body: JSON.stringify({ token: "t.t.t", expires: 0 }) });
    return r.abort();
  });
  const settings = { v: 6, controls: "bar", nudge: false, streakMoment: false, sampleAdded: true, theme: "dark", plainPlay: true, metronome: false, countIn: !!c.countIn, tipsSeen: tips,
    ...(c.music ? { plainPlay: false, appleMusic: true, appleMusicToken: "https://tabs-musickit.example.workers.dev/token" } : {}) };
  const lib = { songs: [c.song], sets: [], trash: [], opening: { step: 6, v: 2, done: 1, seen: 1 }, curriculum: { v: 1, done: {}, box1: 1, settled: ["b:t1"] }, me: { genre: "rock", who: "m" }, settings };
  await page.addInitScript(j => { if (!localStorage.getItem("tabs-v1")) localStorage.setItem("tabs-v1", j); }, JSON.stringify(lib));
  await page.goto(base + "#/song/s");
  await page.waitForSelector("#play");
  if (c.music) await page.waitForFunction(() => JSON.parse(localStorage.getItem("tabs-v1")).songs[0].timed?.at?.length >= 4);
  await page.evaluate(() => document.fonts.ready);
  await page.waitForTimeout(700);
  await page.clock.pauseAt(new Date("2026-12-20T15:01:00Z"));
  await page.evaluate(async () => { window.A = await import("./app.js"); window.S = await import("./stage.js"); window.song = JSON.parse(localStorage.getItem("tabs-v1")).songs[0]; });
  /* everything the movement is worked out from, so a native page can be given the same layout */
  const layout = await page.evaluate(() => {
    const top = document.getElementById("sheet").getBoundingClientRect().top, d = A.diag, lines = A.sheetLines();
    return { screen: [innerWidth, innerHeight], pageHeight: document.documentElement.scrollHeight, sheetTop: top + scrollY,
      rows: d.blocks.map(b => ({ y: b.y, h: b.el.getBoundingClientRect().height, line: lines.indexOf(b.el), text: b.el.textContent.trim().slice(0, 24) })),
      chords: d.seq.map((x, i) => ({ name: x.name, y: x.y, at: S.chordTop(i) - top })) };
  });
  layout.sheetTop = r1(layout.sheetTop); layout.rows.forEach(x => { x.y = r1(x.y); x.h = r1(x.h); }); layout.chords.forEach(x => { x.y = r1(x.y); x.at = r1(x.at); });
  const timed = await page.evaluate(() => song.timed?.at || null);
  const frames = [];
  const look = async t => {
    const s = await page.evaluate(() => { const w = S.where(song), m = window.mkMusic; return [scrollY, w.b, w.from, w.next, w.chordT, w.progress, w.sec, document.querySelector(".countin")?.textContent || null, document.body.classList.contains("playing"), m?.isPlaying ? m.currentPlaybackTime : null]; });
    frames.push([t, r1(s[0]), s[1], s[2], s[3], r3(s[4]), r3(s[5]), s[6], s[7] && +s[7], s[8], s[9] == null ? null : r3(s[9])]);
  };
  const tap = () => page.evaluate(() => document.getElementById("play").click());
  if (c.music) { /* load the stand-in player first, which takes real time, then go back to the top */
    await tap();
    for (let i = 0; i < 100 && !(await page.evaluate(() => window.mkMusic?.isPlaying && document.body.classList.contains("playing"))); i++) { await page.clock.runFor(100); await real(30); }
    if (!(await page.evaluate(() => window.mkMusic?.isPlaying))) throw new Error(`${c.id}: the recording never started`);
    await tap(); await page.evaluate(() => { mkMusic.pause(); mkMusic.seekToTime(0); scrollTo(0, 0); }); await real(50); await page.clock.runFor(2000); await real(50);
    if (await page.evaluate(() => scrollY || mkMusic.isPlaying)) throw new Error(`${c.id}: did not go back to the top`);
  }
  await look(0); await tap(); await real(50);
  for (let t = STEP; t <= c.run; t += STEP) {
    /* a scroll the page made itself is told to it in real time, so those runs step finely and wait for it */
    if (c.fine) for (let k = 0; k < STEP; k += 40) { await page.clock.runFor(40); await real(30); } else await page.clock.runFor(STEP);
    await look(t);
    const a = c.acts?.[t]; if (!a) continue;
    if (a === "tapPlay") await tap();
    else if (a[0] === "wheel") { const y = await page.evaluate(() => scrollY); await page.mouse.move(195, 500); await page.mouse.wheel(0, a[1]); while (await page.evaluate(() => scrollY) < y + a[1]) await new Promise(k => setTimeout(k, 20)); }
    else if (a[0] === "stall") await page.evaluate(h => mkMusic.hold(h), a[1]);
    else if (a[0] === "seek") await page.evaluate(s => mkMusic.seekToTime(s), a[1]);
  }
  await ctx.close();
  if (errors.length) throw new Error(`${c.id}: ${errors[0]}`);
  return { id: c.id, song: c.song, countIn: !!c.countIn, timed, acts: c.acts || {}, layout, frames };
}
const cases = [];
for (let i = 0; i < CASES.length; i += 4) cases.push(...await Promise.all(CASES.slice(i, i + 4).map(record)));
await browser.close(); server.close();
const commit = execFileSync("git", ["-C", root, "rev-parse", "HEAD"], { encoding: "utf8" }).trim();
const head = { louie: "5.22.5", commit, step: STEP, readAt: 0.4, frame: ["ms since Play", "scrollY", "line (index in rows)", "chord (index in chords)", "next chord", "share of this chord", "share of the song", "section", "count-in number", "playing", "recording seconds"] };
fs.mkdirSync(outDir, { recursive: true });
fs.writeFileSync(path.join(outDir, "page.json"), JSON.stringify(head).slice(0, -1) + ',"cases":[\n' + cases.map(c => JSON.stringify(c)).join(",\n") + "\n]}\n");
for (const c of cases) console.log(c.id.padEnd(52), c.frames.length, "looks; end", JSON.stringify(c.frames.at(-1)));
