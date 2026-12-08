// "How to get it": the secret made in the browser, its hash as the setup page computes it
// (scripts/setup_web.py, hash_secret), the cloud config and the link to the setup page.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

import {
  ALPHABET,
  SECRET_LENGTH,
  hashSecret,
  makeSecret,
  serverAddress,
  setupLink,
  withHash,
} from "../src/assets/get.js";

const block = readFileSync(new URL("../../deploy/cloud-init.yaml", import.meta.url), "utf8");

test("the secret is drawn from the setup page's alphabet", () => {
  for (let i = 0; i < 50; i += 1) {
    const secret = makeSecret();
    assert.equal(secret.length, SECRET_LENGTH);
    assert.ok([...secret].every((c) => ALPHABET.includes(c)));
  }
  assert.notEqual(makeSecret(), makeSecret());
});

test("no letter is likelier than another: bytes past the last full round are dropped", () => {
  // 29 letters: 256 % 29 = 24, so bytes 232..255 must be skipped, never folded onto A..
  const biased = () => new Uint8Array(64).fill(240);
  const fair = () => Uint8Array.from({ length: 64 }, (_, i) => i);
  let calls = 0;
  const once = (n) => (calls++ === 0 ? biased(n) : fair(n));
  const secret = makeSecret(once);
  assert.equal(secret.slice(0, 5), ALPHABET.slice(0, 5));
});

test("the hash is the one the setup page compares, typed sloppily or not", async () => {
  const expected = "f316ebe13da753d1a5cbadcedb68f34b153a61ed10db2f7cb2a33d6d7f6d17a0";
  assert.equal(await hashSecret("Q7RT2XM9PHKWZ4NCB8YJ6GF3DSA"), expected);
  assert.equal(await hashSecret(" q7rt2-xm9ph kwz4n-cb8yj-6gf3dsa "), expected);
});

test("the cloud config gets the hash in place of its commented line, and nothing else", async () => {
  const hash = await hashSecret(makeSecret());
  const made = withHash(block, hash);
  assert.match(made, new RegExp(`^ {6}LINEUP_SETUP_HASH=${hash}$`, "m"));
  assert.doesNotMatch(made, /# LINEUP_SETUP_HASH/);
  assert.equal(made.replace(/^ *LINEUP_SETUP_HASH=.*$/m, ""), block.replace(/^ *# LINEUP_SETUP_HASH=.*$/m, ""));
  assert.throws(() => withHash(block, "not-a-hash"));
});

test("a server's address is an IPv4 address or a DNS name, nothing else", () => {
  assert.equal(serverAddress(" 203.0.113.5 "), "203.0.113.5");
  assert.equal(serverAddress("https://Lineup.Example.com/setup"), "lineup.example.com");
  for (const bad of ["", "256.1.1.1", "203.0.113", "evil.com#x@other", "a b.com", "javascript:alert(1)", "localhost"]) {
    assert.equal(serverAddress(bad), null, bad);
  }
});

test("the link carries the secret after #, never in the path or the query", () => {
  const url = new URL(setupLink("203.0.113.5", "Q7RT2XM9PHKWZ4NCB8YJ6GF3DSA"));
  assert.equal(url.protocol, "https:");
  assert.equal(url.pathname, "/setup");
  assert.equal(url.search, "");
  assert.equal(url.hash, "#Q7RT2XM9PHKWZ4NCB8YJ6GF3DSA");
});
