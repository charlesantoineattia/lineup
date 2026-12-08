// The docs' search and menu. The index is a module site/build.py writes from the docs
// (data-index on the search field), loaded the first time the field is used. Results are
// built with textContent only: the index holds the docs' words, never markup. Every code
// block gets a Copy button (copy.js).

import { addCopyButtons } from "./copy.js";

const MAX_RESULTS = 12;
const CONTEXT = 70;

export function fold(text) {
  return text.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
}

export function terms(query) {
  return fold(query).split(/[^\p{L}\p{N}_-]+/u).filter((term) => term.length > 1);
}

export function search(index, query) {
  const wanted = terms(query);
  if (!wanted.length) return [];
  const found = [];
  for (const entry of index) {
    const page = fold(entry.p);
    const heading = fold(entry.h);
    const text = fold(entry.t);
    let score = 0;
    for (const term of wanted) {
      const inHeading = heading.includes(term);
      const inPage = page.includes(term);
      const inText = text.includes(term);
      if (!inHeading && !inPage && !inText) {
        score = 0;
        break;
      }
      score += (inHeading ? 8 : 0) + (inPage ? 4 : 0) + (inText ? 1 : 0);
    }
    if (score) found.push({ entry, score });
  }
  found.sort((a, b) => b.score - a.score);
  return found.slice(0, MAX_RESULTS).map((item) => item.entry);
}

// The words around the first term found: [before, match, after].
export function snippet(text, query) {
  const folded = fold(text);
  let at = -1;
  let length = 0;
  for (const term of terms(query)) {
    const index = folded.indexOf(term);
    if (index >= 0 && (at < 0 || index < at)) {
      at = index;
      length = term.length;
    }
  }
  if (at < 0) return [text.slice(0, CONTEXT * 2), "", ""];
  const start = Math.max(0, at - CONTEXT);
  const end = Math.min(text.length, at + length + CONTEXT);
  return [
    (start > 0 ? "…" : "") + text.slice(start, at),
    text.slice(at, at + length),
    text.slice(at + length, end) + (end < text.length ? "…" : ""),
  ];
}

// What the status line says, in the page's language (data-results and data-none).
export function count(words, n) {
  if (!n) return words.none ?? "No results";
  return (words.results ?? "{n} results").replace("{n}", String(n));
}

function results(doc, list, status, index, query, words) {
  list.replaceChildren();
  if (!query.trim()) {
    list.hidden = true;
    status.textContent = "";
    return;
  }
  const found = search(index, query);
  status.textContent = count(words, found.length);
  for (const entry of found) {
    const item = doc.createElement("li");
    const link = doc.createElement("a");
    link.href = entry.u;
    const title = doc.createElement("strong");
    title.textContent = entry.h ? `${entry.p} › ${entry.h}` : entry.p;
    const text = doc.createElement("span");
    const [before, match, after] = snippet(entry.t, query);
    const mark = doc.createElement("mark");
    mark.textContent = match;
    text.append(before, mark, after);
    link.append(title, text);
    item.append(link);
    list.append(item);
  }
  list.hidden = false;
}

function start(doc) {
  doc.documentElement.classList.add("js");
  addCopyButtons(doc, doc.querySelectorAll(".prose pre"), doc.getElementById("copy-status"));
  const menu = doc.getElementById("docs-menu");
  const nav = doc.getElementById("docs-nav");
  if (menu && nav) {
    menu.hidden = false;
    menu.addEventListener("click", () => {
      const open = menu.getAttribute("aria-expanded") !== "true";
      menu.setAttribute("aria-expanded", String(open));
      nav.classList.toggle("open", open);
    });
  }
  const field = doc.getElementById("docs-search");
  const list = doc.getElementById("docs-results");
  const status = doc.getElementById("docs-status");
  if (!field || !list || !status) return;
  field.closest("[hidden]")?.removeAttribute("hidden");
  let index = null;
  let loading = null;
  const load = () => {
    loading ??= import(field.dataset.index).then((module) => {
      index = module.default;
    });
    return loading;
  };
  const update = () =>
    load().then(() => results(doc, list, status, index, field.value, field.dataset));
  field.addEventListener("focus", load, { once: true });
  field.addEventListener("input", update);
  field.addEventListener("keydown", (event) => {
    if (event.key === "Escape") {
      field.value = "";
      update();
    } else if (event.key === "Enter") {
      const first = list.querySelector("a");
      if (first) first.click();
    } else if (event.key === "ArrowDown") {
      const first = list.querySelector("a");
      if (first) {
        event.preventDefault();
        first.focus();
      }
    }
  });
  list.addEventListener("keydown", (event) => {
    const links = [...list.querySelectorAll("a")];
    const at = links.indexOf(doc.activeElement);
    if (event.key === "ArrowDown" && at + 1 < links.length) links[at + 1].focus();
    else if (event.key === "ArrowUp") (at > 0 ? links[at - 1] : field).focus();
    else return;
    event.preventDefault();
  });
  doc.addEventListener("keydown", (event) => {
    const typing = /^(INPUT|TEXTAREA|SELECT)$/.test(doc.activeElement?.tagName ?? "");
    if (event.key === "/" && !typing && !event.metaKey && !event.ctrlKey) {
      event.preventDefault();
      field.focus();
    }
  });
}

if (typeof document !== "undefined") start(document);
