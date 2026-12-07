// The page of a shared link, https://<shared host>/h/<hub host>/<kind>/<rest>, when Lineup is
// not installed: it shows the hub's host and a button to https://<hub host>/lineup/<kind>/<rest>,
// and never moves on by itself. hubUrl mirrors link_host.hub_url in the agent's code; both are
// checked against tests/fixtures/shared-links.json.

const SHARED_PREFIX = "/h";
const LINEUP_ROUTE = "/lineup";
const MAX_PATH = 2048;
const LABEL = /^(?!-)[a-z0-9-]{1,63}(?<!-)$/;
const TLD = /^(?:[a-z]{2,63}|xn--[a-z0-9-]{1,59})$/;
const KIND = /^[A-Za-z]+$/;
const SEGMENT = /^(?:[A-Za-z0-9._~-]|%[0-9A-Fa-f]{2})+$/;
const DOTS = /^(?:\.|%2e){1,2}$/i;
const QUERY = { m: /^[0-9]{1,9}$/, new: /^[a-z]{1,16}$/ };

export function hostname(text) {
  const host = (text ?? "").trim().toLowerCase();
  if (!host || host.length > 253 || !/^[\x00-\x7f]*$/.test(host)) return null;
  const labels = host.split(".");
  if (labels.length < 2 || !labels.every((label) => LABEL.test(label))) return null;
  return TLD.test(labels[labels.length - 1]) ? host : null;
}

export function hubHost(text, sharedHost) {
  const host = hostname(text);
  const shared = hostname(sharedHost) ?? "";
  if (host === null || host === shared || host.endsWith(`.${shared}`)) return null;
  return host;
}

function keptQuery(query) {
  const kept = new Map();
  for (const [name, value] of new URLSearchParams(query.replace(/^\?/, ""))) {
    const rule = Object.hasOwn(QUERY, name) ? QUERY[name] : null;
    if (rule && value && !kept.has(name) && rule.test(value)) kept.set(name, value);
  }
  return kept.size ? `?${new URLSearchParams([...kept]).toString()}` : "";
}

export function hubUrl(path, query, sharedHost) {
  if (path.length > MAX_PATH || !path.startsWith(`${SHARED_PREFIX}/`)) return null;
  const tail = path.slice(SHARED_PREFIX.length + 1);
  const slash = tail.indexOf("/");
  const host = hubHost(slash < 0 ? tail : tail.slice(0, slash), sharedHost);
  if (host === null) return null;
  const rest = (slash < 0 ? "" : tail.slice(slash + 1)).replace(/\/$/, "");
  const segments = rest ? rest.split("/") : [];
  if (segments.length) {
    const kind = segments[0];
    if (!KIND.test(kind) || kind.toLowerCase() === "pair") return null;
    segments[0] = kind.toLowerCase();
    for (const segment of segments.slice(1)) {
      if (!SEGMENT.test(segment) || DOTS.test(segment)) return null;
    }
  }
  return `https://${host}${LINEUP_ROUTE}/${segments.join("/")}${keptQuery(query)}`;
}

function render(doc, location) {
  const main = doc.getElementById("main");
  const url = hubUrl(location.pathname, location.search, main.dataset.sharedHost);
  const target = url ? new URL(url) : null;
  if (!target || target.protocol !== "https:" || target.username || target.password || target.port) {
    doc.getElementById("refused").hidden = false;
    return;
  }
  const rest = target.pathname.slice(LINEUP_ROUTE.length + 1);
  doc.getElementById("host").textContent = target.hostname;
  doc.getElementById("path").textContent = rest || doc.getElementById("home-label").content.textContent;
  doc.getElementById("target").textContent = target.href;
  doc.getElementById("open").href = target.href;
  doc.getElementById("ask").hidden = false;
}

if (typeof document !== "undefined") render(document, window.location);
