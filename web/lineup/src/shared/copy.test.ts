/**
 * French typography in every copy module (`**\/copy.ts`): a typographic apostrophe, and a
 * narrow no-break space before ? ! : ; (never a plain or a wide no-break one). Functions are
 * called with sample arguments so their sentences are checked too.
 */

import { describe, expect, it } from 'vitest';

const modules = import.meta.glob('../**/copy.ts', { eager: true }) as Record<string, Record<string, unknown>>;

function strings(value: unknown, path: string, out: [string, string][]): void {
  if (typeof value === 'string') {
    out.push([path, value]);
  } else if (typeof value === 'function') {
    const fn = value as (...args: unknown[]) => unknown;
    for (const sample of [2, 'mot']) {
      let result: unknown;
      try {
        result = fn(...Array.from({ length: Math.max(fn.length, 1) }, () => sample));
      } catch {
        result = undefined;
      }
      if (typeof result === 'string') out.push([`${path}(${String(sample)})`, result]);
    }
  } else if (value && typeof value === 'object') {
    for (const [key, child] of Object.entries(value)) strings(child, `${path}.${key}`, out);
  }
}

const all: [string, string][] = [];
for (const [file, exports] of Object.entries(modules)) {
  for (const [name, value] of Object.entries(exports)) strings(value, `${file}:${name}`, all);
}

describe('copy modules', () => {
  it('are found', () => {
    expect(Object.keys(modules).length).toBeGreaterThan(10);
    expect(all.length).toBeGreaterThan(100);
  });

  it('use the typographic apostrophe', () => {
    const wrong = all.filter(([, text]) => /[A-Za-zÀ-ÿ]'[A-Za-zÀ-ÿ]/.test(text));
    expect(wrong).toEqual([]);
  });

  it('put a narrow no-break space before ? ! : ;', () => {
    // A URL or a time ("hub://pair?host", "14:32") has no space before its sign at all.
    const wrong = all.filter(([, text]) => /[  ][?!:;]/.test(text));
    expect(wrong).toEqual([]);
  });
});
