// The docs' search (site/src/assets/docs.js): accents and case ignored, every word must be
// found, headings rank first, and the snippet shows the words around the first match.
import assert from "node:assert/strict";
import { test } from "node:test";

import { count, fold, search, snippet, terms } from "../src/assets/docs.js";

const index = [
  { p: "Setup, step by step", h: "2. The model", u: "/docs/setup/#2-the-model", t: "Claude, OpenAI, Mistral, a local model with Ollama." },
  { p: "Home devices", h: "Philips Hue", u: "/docs/home-devices/#philips-hue", t: "Lights and scenes through the bridge. A model of bulb." },
  { p: "Où vous êtes", h: "Lieux", u: "/docs/location/#lieux", t: "Les lieux à l'arrivée." },
];

test("accents and case are folded", () => {
  assert.equal(fold("Où ÊTES"), "ou etes");
  assert.deepEqual(terms("  The  model! "), ["the", "model"]);
});

test("every word must be found, headings first", () => {
  assert.deepEqual(search(index, "model").map((e) => e.u), [
    "/docs/setup/#2-the-model",
    "/docs/home-devices/#philips-hue",
  ]);
  assert.deepEqual(search(index, "model ollama").map((e) => e.u), ["/docs/setup/#2-the-model"]);
  assert.deepEqual(search(index, "ou etes").map((e) => e.u), ["/docs/location/#lieux"]);
  assert.deepEqual(search(index, "nothing-here"), []);
  assert.deepEqual(search(index, " "), []);
});

test("the snippet surrounds the first match", () => {
  const [before, match, after] = snippet(index[0].t, "ollama");
  assert.equal(match, "Ollama");
  assert.ok(before.endsWith("with "));
  assert.ok(after.startsWith("."));
});

test("the status line speaks the page's language", () => {
  const fr = { results: "{n} résultats", none: "Aucun résultat" };
  assert.equal(count(fr, 3), "3 résultats");
  assert.equal(count(fr, 0), "Aucun résultat");
  assert.equal(count({}, 2), "2 results");
  assert.equal(count({}, 0), "No results");
});

test("the script builds results without markup", async () => {
  const { readFile } = await import("node:fs/promises");
  const source = await readFile(new URL("../src/assets/docs.js", import.meta.url), "utf8");
  assert.ok(!source.includes("innerHTML"));
  assert.ok(!source.includes("insertAdjacentHTML"));
  assert.ok(!source.includes("eval("));
});
