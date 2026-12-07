// The shared link's page reads links exactly as the agent's link_host.hub_url does.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

import { hubHost, hubUrl } from "../src/assets/h.js";

const fixture = JSON.parse(
  readFileSync(new URL("../../tests/fixtures/shared-links.json", import.meta.url), "utf8"),
);

for (const { path, query, url } of fixture.cases) {
  test(`${path}${query}`, () => {
    assert.equal(hubUrl(path, query, fixture.shared_host), url);
  });
}

test("a hub host is a plain DNS name", () => {
  for (const host of ["", null, undefined, "192.0.2.10", "hub", "hub.example.com:443", "a..b"]) {
    assert.equal(hubHost(host, fixture.shared_host), null);
  }
  assert.equal(hubHost("Hub.Example.com", fixture.shared_host), "hub.example.com");
});

test("every address out is https on the hub, under /lineup", () => {
  for (const { path, query } of fixture.cases) {
    const url = hubUrl(path, query, fixture.shared_host);
    if (url === null) continue;
    const parsed = new URL(url);
    assert.equal(parsed.protocol, "https:");
    assert.equal(parsed.port, "");
    assert.equal(parsed.username + parsed.password, "");
    assert.ok(parsed.pathname.startsWith("/lineup/"));
  }
});
