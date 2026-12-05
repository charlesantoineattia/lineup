// Screenshots of the Dev screens against a mock hub: `npm run build && node scripts/screenshots-dev.mjs`.
//
// Same setup as screenshots.mjs (vite preview of dist/, /hub/v1 answered from the hub's
// fixtures, the clock pinned to their day in Paris), with the dev endpoints. Writes
// screenshots/dev-<screen>-<light|dark>-<width>.png.

import { mkdirSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { chromium } from 'playwright';
import { preview } from 'vite';

const here = dirname(fileURLToPath(import.meta.url));
const root = join(here, '..');
const fixtures = join(root, 'src', 'test', 'responses');
const out = join(root, 'screenshots');
const fixture = (name) => readFileSync(join(fixtures, `${name}.json`), 'utf8');

const NOW = new Date('2026-11-26T14:35:00Z');
const PR = 'widgets-412-117f2240';

const pair = JSON.parse(fixture('device-pair'));
const session = { token: pair.token, device: { ...pair.device, name: 'PC', platform: 'windows', machine: 'windows' } };

const API = {
  'GET /hub/v1/overview': () => fixture('overview'),
  'GET /hub/v1/about': () => fixture('about'),
  'GET /hub/v1/devices/me': () => JSON.stringify({ device: session.device }),
  'GET /hub/v1/dev': () => fixture('dev'),
  [`GET /hub/v1/dev/prs/${PR}/checks/build`]: () => fixture('dev-check-job'),
  [`GET /hub/v1/dev/prs/${PR}/checks/lint`]: () => fixture('dev-check-job-passed'),
  'GET /hub/v1/dev/builds/b_29e80fbb': () => fixture('dev-build'),
};

const SHOTS = [
  { name: 'dev-pr', path: `/lineup/pr/${PR}`, ready: 'Nouveautés' },
  { name: 'dev-check', path: `/lineup/pr/${PR}?check=build`, ready: 'Journal' },
  { name: 'dev-pr-ado', path: '/lineup/pr/shop-api-77-4dfef293', ready: 'Infos' },
  { name: 'dev-run', path: '/lineup/run/b_29e80fbb', ready: '3 tests failed' },
];

async function launch() {
  const options = { headless: true };
  if (process.env.LINEUP_CHROMIUM) return chromium.launch({ ...options, executablePath: process.env.LINEUP_CHROMIUM });
  if (process.env.LINEUP_BROWSER_CHANNEL) return chromium.launch({ ...options, channel: process.env.LINEUP_BROWSER_CHANNEL });
  try {
    return await chromium.launch(options);
  } catch {
    return chromium.launch({ ...options, channel: 'chrome' });
  }
}

async function shoot(browser, base, { name, path, ready }, scheme, width, height) {
  const context = await browser.newContext({
    viewport: { width, height },
    colorScheme: scheme,
    locale: 'fr-FR',
    timezoneId: 'Europe/Paris',
    serviceWorkers: 'block',
  });
  const page = await context.newPage();
  await page.clock.setFixedTime(NOW);
  await page.addInitScript((value) => window.localStorage.setItem('lineup.session.v1', value), JSON.stringify(session));
  await page.route('**/hub/v1/**', (route) => {
    const request = route.request();
    const url = new URL(request.url());
    const answer = API[`${request.method()} ${decodeURIComponent(url.pathname)}`];
    if (!answer) {
      return route.fulfill({ status: 404, contentType: 'application/json', body: '{"detail":"Not found.","code":"not_found"}' });
    }
    return route.fulfill({ status: 200, contentType: 'application/json', body: answer() });
  });
  await page.goto(`${base}${path}`);
  await page.waitForLoadState('networkidle');
  await page.getByText(ready, { exact: false }).first().waitFor();
  await page.evaluate(() => document.fonts.ready);
  await page.waitForTimeout(300);
  const file = join(out, `${name}-${scheme}-${width}.png`);
  await page.screenshot({ path: file, fullPage: false });
  await context.close();
  return file;
}

const server = await preview({ root, preview: { port: 4174, strictPort: false } });
const base = server.resolvedUrls.local[0].replace(/\/$/, '').replace(/\/lineup$/, '');
mkdirSync(out, { recursive: true });
const browser = await launch();
const files = [];
try {
  for (const scheme of ['light', 'dark']) {
    for (const shot of SHOTS) files.push(await shoot(browser, base, shot, scheme, 1280, 800));
    files.push(await shoot(browser, base, SHOTS[0], scheme, 420, 800));
  }
} finally {
  await browser.close();
  await server.close();
}
for (const file of files) console.log(file);
