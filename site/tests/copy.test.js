// The Copy buttons (site/src/assets/copy.js, wired by get.js and docs.js): the exact text of
// the block, the Clipboard API or the select-all fallback, "Copied ✓" for two seconds and a
// live region, the cloud config never copied without its hash, and nothing the CSP forbids.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { mock, test } from "node:test";

import { SHOWN_MS, blockText, copyBySelection, copyText, wireCopy } from "../src/assets/copy.js";

const YAML = "#cloud-config\nruncmd:\n  - [sh, -c, 'echo  two  spaces']\n\twrite_files: []\n";

// Just enough of a page for the scripts: elements with text, data, children and listeners.
function fakeDocument() {
  const doc = {
    ids: {},
    copied: null,
    activeElement: null,
    createElement: (tag) => element(doc, tag),
    getElementById: (id) => doc.ids[id] ?? null,
    querySelectorAll: () => [],
    execCommand(command) {
      const area = doc.body.children.find((child) => child.tag === "textarea");
      if (command !== "copy" || !area || area.selected === null) return false;
      doc.copied = area.value.slice(...area.selected);
      return true;
    },
  };
  doc.body = element(doc, "body");
  doc.defaultView = { getSelection: () => null };
  return doc;
}

function element(doc, tag, id) {
  const listeners = {};
  const node = {
    tag,
    ownerDocument: doc,
    dataset: {},
    attributes: {},
    children: [],
    hidden: false,
    selected: null,
    textContent: "",
    setAttribute(name, value) {
      this.attributes[name] = value;
    },
    append(...children) {
      for (const child of children) {
        child.parent = this;
        this.children.push(child);
      }
    },
    remove() {
      const siblings = this.parent?.children ?? [];
      siblings.splice(siblings.indexOf(this), 1);
    },
    replaceChildren(...children) {
      this.textContent = children.map((c) => (typeof c === "string" ? c : c.textContent)).join("");
      this.children = children.filter((c) => typeof c !== "string");
    },
    select() {
      this.selected = [0, this.value.length];
    },
    setSelectionRange(start, end) {
      this.selected = [start, end];
    },
    focus() {
      doc.activeElement = this;
    },
    addEventListener(type, listener) {
      (listeners[type] ??= []).push(listener);
    },
    async dispatch(type) {
      await Promise.all((listeners[type] ?? []).map((listener) => listener({ type })));
    },
  };
  if (id) doc.ids[id] = node;
  return node;
}

function fakeClipboard({ fails = false } = {}) {
  return {
    text: null,
    async writeText(text) {
      if (fails) throw new Error("NotAllowedError");
      this.text = text;
    },
  };
}

function useClipboard(clipboard) {
  Object.defineProperty(globalThis.navigator, "clipboard", { value: clipboard, configurable: true });
}

test("a block's text is copied exactly: spaces, tabs and the last newline kept", async () => {
  const clipboard = fakeClipboard();
  assert.equal(await copyText(YAML, { clipboard }), true);
  assert.equal(clipboard.text, YAML);
  assert.equal(blockText({ textContent: "a:\r\n  b\r\n" }), "a:\n  b\n");
  assert.equal(blockText({ textContent: YAML }), YAML);
});

test("without the Clipboard API, or when it refuses, the text is selected whole and copied", async () => {
  const doc = fakeDocument();
  const button = element(doc, "button");
  button.focus();
  assert.equal(await copyText(YAML, { clipboard: undefined, doc }), true);
  assert.equal(doc.copied, YAML);
  assert.equal(doc.body.children.length, 0, "the text area is taken away");
  assert.equal(doc.activeElement, button, "the focus goes back to the button");

  doc.copied = null;
  assert.equal(await copyText(YAML, { clipboard: fakeClipboard({ fails: true }), doc }), true);
  assert.equal(doc.copied, YAML);
});

test("with no way to copy at all, it says so instead of pretending", async () => {
  assert.equal(await copyText("x", { clipboard: undefined, doc: undefined }), false);
  const doc = fakeDocument();
  doc.execCommand = () => false;
  assert.equal(copyBySelection("x", doc), false);
  assert.equal(doc.body.children.length, 0);
});

test("the button reads Copied ✓ for two seconds, and the live region says it", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const clipboard = fakeClipboard();
  useClipboard(clipboard);
  const doc = fakeDocument();
  const block = element(doc, "code");
  block.textContent = YAML;
  const status = element(doc, "p");
  const button = element(doc, "button");
  button.textContent = "Copier le bloc";
  Object.assign(button.dataset, { done: "Copié", said: "Copié dans le presse-papiers." });
  button.hidden = true;

  wireCopy(button, { block, status });
  assert.equal(button.hidden, false, "shown once the script runs");
  await button.dispatch("click");
  assert.equal(clipboard.text, YAML);
  assert.equal(button.textContent, "Copié ✓");
  assert.equal(button.children[0].attributes["aria-hidden"], "true", "the tick is not read out");
  t.mock.timers.tick(50);
  assert.equal(status.textContent, "Copié dans le presse-papiers.");
  t.mock.timers.tick(SHOWN_MS - 51);
  assert.equal(button.textContent, "Copié ✓");
  t.mock.timers.tick(1);
  assert.equal(button.textContent, "Copier le bloc");
});

test("when copying fails, the block is selected and the live region says to copy by hand", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  useClipboard(fakeClipboard({ fails: true }));
  const doc = fakeDocument();
  doc.execCommand = () => false;
  const ranges = [];
  doc.createRange = () => ({ selectNodeContents: (node) => ranges.push(node) });
  doc.defaultView = { getSelection: () => ({ removeAllRanges() {}, addRange() {} }) };
  const block = element(doc, "code");
  const status = element(doc, "p");
  const button = element(doc, "button");
  button.textContent = "Copy";
  button.dataset.failed = "Could not copy: the text is selected, copy it by hand.";
  wireCopy(button, { block, status });
  await button.dispatch("click");
  assert.equal(button.textContent, "Copy");
  assert.deepEqual(ranges, [block]);
  t.mock.timers.tick(50);
  assert.equal(status.textContent, button.dataset.failed);
});

test("Copy the block before Make my block makes the block, then copies it with its hash", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const clipboard = fakeClipboard();
  useClipboard(clipboard);
  const stored = new Map();
  globalThis.sessionStorage = {
    getItem: (key) => stored.get(key) ?? null,
    setItem: (key, value) => stored.set(key, value),
  };
  const generic = readFileSync(new URL("../../deploy/cloud-init.yaml", import.meta.url), "utf8");
  const doc = fakeDocument();
  const block = element(doc, "code", "cloud-config");
  block.textContent = generic;
  element(doc, "button", "make-block");
  const copy = element(doc, "button", "copy-block");
  copy.textContent = "Copier le bloc";
  Object.assign(copy.dataset, { done: "Copié", made: "Bloc créé avec votre empreinte, et copié." });
  copy.hidden = true;
  element(doc, "form", "open-setup").hidden = true;
  element(doc, "input", "server-address");
  element(doc, "a", "open-link");
  const status = element(doc, "p", "copy-status");
  globalThis.document = doc;
  try {
    await import("../src/assets/get.js");
  } finally {
    delete globalThis.document;
  }
  assert.equal(block.dataset.made, "no", "not selectable until made (site.css)");
  assert.equal(copy.hidden, false);
  await new Promise((resolve) => setImmediate(resolve)); // the hash worked out ahead
  await copy.dispatch("click");

  assert.match(clipboard.text, /^ {6}LINEUP_SETUP_HASH=[0-9a-f]{64}$/m);
  assert.doesNotMatch(clipboard.text, /# LINEUP_SETUP_HASH/);
  assert.equal(clipboard.text, block.textContent, "what is copied is what is shown");
  assert.ok(clipboard.text.endsWith("\n"));
  assert.equal(block.dataset.made, "yes");
  assert.ok(stored.get("lineup-setup-secret"), "the secret behind the hash is kept");
  assert.equal(doc.ids["open-setup"].hidden, false);
  t.mock.timers.tick(50);
  assert.equal(status.textContent, "Bloc créé avec votre empreinte, et copié.");

  // A second copy copies the same block: no new secret behind the user's back.
  const first = clipboard.text;
  t.mock.timers.tick(SHOWN_MS);
  await copy.dispatch("click");
  assert.equal(clipboard.text, first);
  delete globalThis.sessionStorage;
});

test("the pages keep to the CSP: no inline script, handler or style; scripts write no markup", () => {
  const read = (path) => readFileSync(new URL(path, import.meta.url), "utf8");
  const headers = read("../site-headers.conf");
  const csp = headers.match(/Content-Security-Policy "([^"]+)"/)[1];
  assert.match(csp, /script-src 'self';/);
  assert.match(csp, /style-src 'self';/);
  assert.doesNotMatch(csp, /unsafe/);
  for (const page of ["index.html", "doc.html", "features.html", "h.html", "404.html"]) {
    const html = read(`../src/${page}`);
    assert.doesNotMatch(html, /\son[a-z]+\s*=/i, `${page}: an inline handler`);
    assert.doesNotMatch(html, /<script(?![^>]*\ssrc=)[^>]*>/i, `${page}: an inline script`);
    assert.doesNotMatch(html, /\sstyle\s*=/i, `${page}: an inline style`);
  }
  for (const script of ["copy.js", "get.js", "docs.js"]) {
    const source = read(`../src/assets/${script}`);
    for (const banned of ["innerHTML", "outerHTML", "insertAdjacentHTML", "eval(", "new Function", ".style", "'style'", '"style"']) {
      assert.ok(!source.includes(banned), `${script}: ${banned}`);
    }
  }
  const index = read("../src/index.html");
  assert.match(index, /<script type="module" src="\/assets\/get\.js"><\/script>/);
  assert.match(index, /id="copy-status"[^>]*aria-live="polite"/);
  assert.match(index, /<button[^>]*id="copy-block"[^>]*type="button"|<button[^>]*type="button"[^>]*id="copy-block"/);
});
