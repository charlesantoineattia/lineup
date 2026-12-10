/**
 * The contrast DESIGN §14 promises, checked on the tokens themselves (#173, U12–U15): text
 * at 4.5:1, field outlines and status glyphs at 3:1, in every scheme tokens.css defines.
 */

import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';

// Tests run from web/lineup (vitest's root).
const css = readFileSync(join(process.cwd(), 'src/design/tokens.css'), 'utf8');

type Rgb = [number, number, number];

/** The custom properties of the first block that opens with `header`. */
function block(header: string): Record<string, string> {
  const start = css.indexOf(header);
  if (start < 0) throw new Error(`no block ${header}`);
  const body = css.slice(start, css.indexOf('\n}', start));
  return Object.fromEntries([...body.matchAll(/(--[\w-]+):\s*([^;]+);/g)].map((m) => [m[1] ?? '', (m[2] ?? '').trim()]));
}

function colour(value: string | undefined, under: Rgb): Rgb {
  if (value === undefined) throw new Error('no such token');
  const hex = /^#([0-9a-f]{6})$/i.exec(value)?.[1];
  if (hex) return [0, 2, 4].map((i) => parseInt(hex.slice(i, i + 2), 16)) as Rgb;
  const rgba = /^rgba\((\d+),\s*(\d+),\s*(\d+),\s*([\d.]+)\)$/.exec(value);
  if (!rgba) throw new Error(`not a colour: ${value}`);
  const alpha = Number(rgba[4]);
  return [0, 1, 2].map((i) => Number(rgba[i + 1]) * alpha + under[i]! * (1 - alpha)) as Rgb;
}

function luminance([r, g, b]: Rgb): number {
  const lin = (c: number) => (c / 255 <= 0.04045 ? c / 255 / 12.92 : ((c / 255 + 0.055) / 1.055) ** 2.4);
  return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b);
}

function ratio(a: Rgb, b: Rgb): number {
  const [la, lb] = [luminance(a), luminance(b)];
  return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
}

const light = block(':root {');
const dark = { ...light, ...block('@media (prefers-color-scheme: dark)') };
const more = block('@media (prefers-contrast: more) {');
const lightMore = { ...light, ...more };
// The cascade in dark with more contrast: dark, then the contrast block, then its dark one.
const darkMore = { ...dark, ...more, ...block('@media (prefers-contrast: more) and (prefers-color-scheme: dark)') };

const schemes = { light, dark, 'light, more contrast': lightMore, 'dark, more contrast': darkMore };

describe.each(Object.entries(schemes))('tokens in %s', (_, tokens) => {
  const backgrounds = ['--bg', '--bg-grouped', '--bg-elevated', '--bg-sidebar'].map((name) => colour(tokens[name], [255, 255, 255]));

  it('secondary text reads at 4.5:1 on every background', () => {
    for (const bg of backgrounds) expect(ratio(colour(tokens['--label-secondary'], bg), bg)).toBeGreaterThanOrEqual(4.5);
  });

  it('a label on the tint reads at 4.5:1', () => {
    const tint = colour(tokens['--tint'], [255, 255, 255]);
    expect(ratio(colour(tokens['--tint-contrast'], tint), tint)).toBeGreaterThanOrEqual(4.5);
  });

  it('field outlines and status glyphs reach 3:1', () => {
    const bg = colour(tokens['--bg-elevated'], [255, 255, 255]);
    expect(ratio(colour(tokens['--field-border'], bg), bg)).toBeGreaterThanOrEqual(3);
    for (const name of ['--status-pending-text', '--status-ok-text', '--status-attention-text']) {
      expect(ratio(colour(tokens[name], bg), bg)).toBeGreaterThanOrEqual(3);
    }
  });
});
