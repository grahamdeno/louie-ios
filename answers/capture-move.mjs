// Records where the web app puts a dragged chord. Usage: node answers/capture-move.mjs <path to the tabs repo> > answers/move.json
// The songs are made up or in the public domain.
import { pathToFileURL } from "node:url";
import { resolve } from "node:path";
const { moveChordTo } = await import(pathToFileURL(resolve(process.argv[2], "core.js")));
const bodies = [
  "[Verse]\nG              D       G\nI come from Alabama with my banjo\n\nC   G\nOh, Susanna",
  "[G]I come from [D]Alabama with my [G]banjo",
  "Am  C  G  F\nup and down again\r\nG7\nand home",
  "[C]caf\u00e9 [F]\ud83c\udfb8 r\u00edo [G]grande",
  "C D E\nah",
  "G\nshort"
];
const lines = [2, 5, 0, 1, 3, 9];
const cases = [];
for (const body of bodies) for (const line of lines) for (const nth of [0, 1, 2, 4]) for (const to of [-3, 0, 1, 4, 7, 12, 20, 99]) {
  const out = moveChordTo(body, line, nth, to);
  if (out !== body || (nth === 0 && to === 0)) cases.push({ body, line, nth, to, out });
}
process.stdout.write(JSON.stringify(cases, null, 0).replaceAll("},{", "},\n{") + "\n");
