// "How to get it" on the landing page: the cloud config of deploy/cloud-init.yaml with the
// hash of a setup secret made here, in this browser, and the link that opens the new
// server's setup page with that secret after "#". The secret never leaves this tab: not to
// this site (nothing is sent anywhere), not to the provider (it gets the hash), not to the
// server's logs (what follows "#" is never sent with a request).

import { wireCopy } from './copy.js';

// The setup page's alphabet (scripts/setup_web.py): no 0/O, 1/I/L, U/V to mix up.
export const ALPHABET = '23456789ABCDEFGHJKMNPQRSTWXYZ';
export const SECRET_LENGTH = 27; // about 131 bits
const KEY = 'lineup-setup-secret';

export function makeSecret(random = (n) => crypto.getRandomValues(new Uint8Array(n))) {
  let out = '';
  while (out.length < SECRET_LENGTH) {
    for (const byte of random(64)) {
      // Rejection sampling: no letter more likely than another.
      if (byte < 256 - (256 % ALPHABET.length) && out.length < SECRET_LENGTH) {
        out += ALPHABET[byte % ALPHABET.length];
      }
    }
  }
  return out;
}

export async function hashSecret(secret, subtle = crypto.subtle) {
  const normalized = [...secret.toUpperCase()].filter((c) => ALPHABET.includes(c)).join('');
  const digest = await subtle.digest('SHA-256', new TextEncoder().encode(normalized));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** The block of deploy/cloud-init.yaml with the hash in place of its commented line. */
export function withHash(block, hash) {
  if (!/^[0-9a-f]{64}$/.test(hash)) throw new Error('not a SHA-256');
  return block.replace(/^(\s*)# LINEUP_SETUP_HASH=.*$/m, `$1LINEUP_SETUP_HASH=${hash}`);
}

/** A server's address as typed: an IPv4 address or a DNS name, nothing else. */
export function serverAddress(typed) {
  const value = String(typed || '').trim().toLowerCase().replace(/^https?:\/\//, '').replace(/\/.*$/, '');
  const ipv4 = /^(25[0-5]|2[0-4]\d|1?\d?\d)(\.(25[0-5]|2[0-4]\d|1?\d?\d)){3}$/;
  const name = /^(?=.{1,253}$)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$/;
  return ipv4.test(value) || name.test(value) ? value : null;
}

export function setupLink(address, secret) {
  return `https://${address}/setup#${secret}`;
}

/**
 * A secret and its block, the hash worked out ahead: "Copy the block" pressed before "Make
 * my block" makes the block and copies it in the same click, with no wait that would cost
 * the click its right to write to the clipboard. The secret is kept only once used.
 */
export function prepare(generic, secret = makeSecret(), hash = hashSecret) {
  const next = { secret, block: null };
  next.ready = hash(secret).then((digest) => {
    next.block = withHash(generic, digest);
    return next;
  });
  return next;
}

function wire() {
  const block = document.getElementById('cloud-config');
  const make = document.getElementById('make-block');
  const copy = document.getElementById('copy-block');
  const form = document.getElementById('open-setup');
  const input = document.getElementById('server-address');
  const open = document.getElementById('open-link');
  const status = document.getElementById('copy-status');
  if (!block || !make || !form) return;
  const generic = block.textContent;

  function show(made) {
    sessionStorage.setItem(KEY, made.secret);
    block.textContent = made.block;
    block.dataset.made = 'yes';
    form.hidden = false;
  }

  // The next block to show; taken, it is replaced at once by a new one.
  let next = null;
  function take() {
    const taken = next;
    next = prepare(generic);
    return taken;
  }

  // Never a block without the hash on the clipboard: until it is made, the block cannot be
  // selected (site.css) and its Copy button makes it first. Without this script the block
  // stays selectable: the server then shows a setup code on its console instead.
  block.dataset.made = 'no';
  const kept = sessionStorage.getItem(KEY);
  next = kept ? prepare(generic, kept) : prepare(generic);
  const restoring = kept ? take().ready.then(show) : null;
  make.addEventListener('click', async () => {
    const taken = take();
    show(taken.block ? taken : await taken.ready);
  });
  wireCopy(copy, {
    block,
    status,
    before() {
      if (block.dataset.made === 'yes') return undefined;
      if (restoring) return restoring.then(() => undefined);
      const taken = take();
      if (taken.block) {
        show(taken);
        return copy.dataset.made;
      }
      return taken.ready.then((made) => {
        show(made);
        return copy.dataset.made;
      });
    },
  });
  for (const button of document.querySelectorAll('button[data-copy]')) {
    const target = document.getElementById(button.dataset.copy);
    if (target) wireCopy(button, { block: target, status });
  }
  input.addEventListener('input', () => {
    const address = serverAddress(input.value);
    const secret = sessionStorage.getItem(KEY);
    open.hidden = !(address && secret);
    if (address && secret) open.href = setupLink(address, secret);
  });
  form.addEventListener('submit', (event) => event.preventDefault());
}

if (typeof document !== 'undefined') wire();
