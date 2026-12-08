/**
 * Whether a link of the chat opens straight away or asks first (apple/DESIGN.md §7.13). The
 * same rules, on the same cases, as the native app's `LinkCheck.swift`: both are tested
 * against `linkCheck.cases.json`.
 *
 * The URL is read by hand, the way a browser reads it (a backslash ends the host too), so what
 * the warning names is the host that would really open.
 */

export type LinkAction = 'open' | 'app' | 'ask' | 'block';
export type LinkReason = 'scheme' | 'userinfo' | 'ip' | 'homograph' | 'shortener' | 'mismatch' | 'unfamiliar' | 'deeplink';
export type ReadLevel = 'none' | 'others' | 'hostile' | string;

export const REASONS: LinkReason[] = ['scheme', 'userinfo', 'ip', 'homograph', 'shortener', 'mismatch', 'unfamiliar', 'deeplink'];

export interface LinkVerdict {
  action: LinkAction;
  /** The host the link would really open, as written (lower case, no port). */
  host: string | null;
  reasons: LinkReason[];
}

/** Link shorteners: where they lead is only known once opened. */
export const SHORTENERS = new Set([
  'bit.ly', 'bitly.com', 'tinyurl.com', 't.co', 'goo.gl', 'ow.ly', 'is.gd', 'buff.ly', 'rebrand.ly',
  'cutt.ly', 'shorturl.at', 'tiny.cc', 'rb.gy', 't.ly', 's.id', 'lnkd.in', 'v.gd', 'bl.ink', 'short.io',
  'tiny.one', 'shorte.st', 'adf.ly', 'x.co', 'trib.al', 'qrco.de',
]);

const BLOCKED_SCHEMES = new Set(['javascript', 'data', 'file', 'vbscript', 'blob']);

/** `www.Example.org.` -> `example.org`: the form sites are compared in. */
export function normalized(host: string): string {
  let value = host.toLowerCase();
  while (value.endsWith('.')) value = value.slice(0, -1);
  return value.startsWith('www.') ? value.slice(4) : value;
}

/** `host` is `site` or one of its subdomains. */
function covers(site: string, host: string): boolean {
  const bare = normalized(site);
  return host === bare || host.endsWith(`.${bare}`);
}

function isAddress(host: string): boolean {
  if (host.startsWith('[') || host.includes(':')) return true;
  if (/^[0-9]+$/.test(host)) return true;
  if (/^0x[0-9a-f]+$/.test(host)) return true;
  return /^[0-9]{1,3}(\.[0-9]{1,3}){3}$/.test(host);
}

const SEPARATORS = /[\s()<>[\]{}"'«»,;]+/u;

function tokens(text: string): string[] {
  return text.split(SEPARATORS).filter(Boolean);
}

/** The site a word names, or null: `https://www.Example.net/a` -> `example.net`. */
function hostOfToken(token: string): string | null {
  let word = token;
  while (word && '.:!?'.includes(word[word.length - 1]!)) word = word.slice(0, -1);
  const scheme = word.indexOf('://');
  if (scheme >= 0) word = word.slice(scheme + 3);
  const end = word.search(/[/?#\\]/);
  if (end >= 0) word = word.slice(0, end);
  const at = word.lastIndexOf('@');
  if (at >= 0) word = word.slice(at + 1);
  const colon = word.lastIndexOf(':');
  if (colon >= 0) word = word.slice(0, colon);
  const host = word.toLowerCase();
  const labels = host.split('.');
  const tld = labels[labels.length - 1]!;
  if (labels.length < 2 || !/^[a-z]{2,24}$/.test(tld)) return null;
  const valid = labels
    .slice(0, -1)
    .every((label) => label.length > 0 && label.length <= 63 && /^[a-z0-9-]+$/.test(label) && !label.startsWith('-') && !label.endsWith('-'));
  return valid ? normalized(host) : null;
}

function firstHost(text: string): string | null {
  for (const token of tokens(text)) {
    const host = hostOfToken(token);
    if (host) return host;
  }
  return null;
}

/** The sites named in the user's own words: links, bare names, email addresses. */
export function userHosts(text: string): string[] {
  const hosts: string[] = [];
  for (const token of tokens(text)) {
    const host = hostOfToken(token);
    if (host && !hosts.includes(host)) hosts.push(host);
  }
  return hosts;
}

interface Parsed {
  scheme: string;
  host: string | null;
  userinfo: boolean;
}

/** A URL read like a browser reads it. */
function parse(raw: string): Parsed | null {
  const url = raw.trim();
  const colon = url.indexOf(':');
  if (colon < 0) return null;
  const scheme = url.slice(0, colon).toLowerCase();
  if (!/^[a-z][a-z0-9+.-]*$/.test(scheme)) return null;
  let rest = url.slice(colon + 1);
  if (!rest.startsWith('//') && !rest.startsWith('\\\\')) return { scheme, host: null, userinfo: false };
  rest = rest.slice(2);
  const end = rest.search(/[/?#\\]/);
  const authority = end >= 0 ? rest.slice(0, end) : rest;
  const at = authority.lastIndexOf('@');
  let hostPort = at >= 0 ? authority.slice(at + 1) : authority;
  if (hostPort.startsWith('[')) {
    const close = hostPort.indexOf(']');
    if (close >= 0) return { scheme, host: hostPort.slice(0, close + 1).toLowerCase(), userinfo: at >= 0 };
  }
  const portColon = hostPort.lastIndexOf(':');
  if (portColon >= 0 && /^[0-9]*$/.test(hostPort.slice(portColon + 1))) hostPort = hostPort.slice(0, portColon);
  let host = hostPort.toLowerCase();
  while (host.endsWith('.')) host = host.slice(0, -1);
  return { scheme, host, userinfo: at >= 0 };
}

/**
 * @param text what the link shows, when it is not the URL itself (`[text](url)`).
 * @param read what the request that wrote the message had read.
 * @param known the sites the user sent or opened in this thread (`userHosts`).
 */
export function checkLink(url: string, { text, read, known = [] }: { text?: string | null; read: ReadLevel; known?: Iterable<string> }): LinkVerdict {
  const parsed = parse(url);
  if (!parsed) return { action: 'block', host: null, reasons: ['scheme'] };
  if (parsed.scheme === 'mailto' || parsed.scheme === 'tel') return { action: 'open', host: null, reasons: [] };
  if (parsed.scheme === 'hub') {
    // Pairing never starts from a chat: only from a QR code or the system.
    const screen = parsed.host ?? '';
    if (screen === 'pair') return { action: 'block', host: null, reasons: ['deeplink'] };
    if (url.includes('?') && read !== 'none') return { action: 'ask', host: `hub://${screen}`, reasons: ['deeplink'] };
    return { action: 'app', host: null, reasons: [] };
  }
  if (BLOCKED_SCHEMES.has(parsed.scheme)) return { action: 'block', host: null, reasons: ['scheme'] };
  const reasons = new Set<LinkReason>();
  if (parsed.scheme !== 'http' && parsed.scheme !== 'https') reasons.add('scheme');
  const host = parsed.host;
  if (!host) return { action: 'block', host: null, reasons: ['scheme'] };
  if (parsed.userinfo) reasons.add('userinfo');
  if (isAddress(host)) reasons.add('ip');
  // eslint-disable-next-line no-control-regex
  if (/[^\x00-\x7f]/.test(host) || host.includes('%') || host.split('.').some((label) => label.startsWith('xn--'))) {
    reasons.add('homograph');
  }
  const bare = normalized(host);
  if (SHORTENERS.has(bare)) reasons.add('shortener');
  const shown = text ? firstHost(text) : null;
  if (shown && !covers(shown, bare)) reasons.add('mismatch');
  if (read !== 'none' && ![...known].some((site) => covers(site, bare))) reasons.add('unfamiliar');
  const ordered = REASONS.filter((reason) => reasons.has(reason));
  return { action: ordered.length ? 'ask' : 'open', host, reasons: ordered };
}
