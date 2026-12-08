import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { REASONS, checkLink, userHosts } from './linkCheck';

// The cases the native app (HubKit LinkCheckTests) is tested on too. Tests run from web/lineup.
interface Cases {
  links: {
    name: string;
    url: string;
    text?: string;
    read: string;
    known?: string[];
    expect: { action: string; host: string | null; reasons: string[] };
  }[];
  userHosts: { text: string; hosts: string[] }[];
}

const cases = JSON.parse(
  readFileSync(join(process.cwd(), 'src', 'features', 'chat', 'linkCheck.cases.json'), 'utf8'),
) as Cases;

describe('link check', () => {
  it.each(cases.links.map((link) => [link.name, link] as const))('%s', (_name, link) => {
    const verdict = checkLink(link.url, { text: link.text, read: link.read, known: link.known ?? [] });
    expect(verdict).toEqual(link.expect);
  });

  it("finds the sites in the user's own words", () => {
    for (const sample of cases.userHosts) expect(userHosts(sample.text)).toEqual(sample.hosts);
  });

  it('has a case for every reason', () => {
    expect(new Set(cases.links.flatMap((link) => link.expect.reasons))).toEqual(new Set(REASONS));
  });
});
