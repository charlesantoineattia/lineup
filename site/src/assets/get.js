// "How to get it" on the landing page: the cloud config of deploy/cloud-init.yaml with the
// hash of a setup secret made here, in this browser, and the link that opens the new
// server's setup page with that secret after "#". The secret never leaves this tab: not to
// this site (nothing is sent anywhere), not to the provider (it gets the hash), not to the
// server's logs (what follows "#" is never sent with a request).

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

function wire() {
  const block = document.getElementById('cloud-config');
  const make = document.getElementById('make-block');
  const copy = document.getElementById('copy-block');
  const form = document.getElementById('open-setup');
  const input = document.getElementById('server-address');
  const open = document.getElementById('open-link');
  if (!block || !make || !form) return;
  const generic = block.textContent;

  async function show(secret) {
    block.textContent = withHash(generic, await hashSecret(secret));
    block.dataset.made = 'yes';
    copy.hidden = false;
    form.hidden = false;
  }

  const kept = sessionStorage.getItem(KEY);
  if (kept) show(kept);
  make.addEventListener('click', async () => {
    const secret = makeSecret();
    sessionStorage.setItem(KEY, secret);
    await show(secret);
  });
  copy.addEventListener('click', async () => {
    await navigator.clipboard.writeText(block.textContent);
    copy.textContent = copy.dataset.done;
  });
  input.addEventListener('input', () => {
    const address = serverAddress(input.value);
    const secret = sessionStorage.getItem(KEY);
    open.hidden = !(address && secret);
    if (address && secret) open.href = setupLink(address, secret);
  });
  form.addEventListener('submit', (event) => event.preventDefault());
}

if (typeof document !== 'undefined') wire();
