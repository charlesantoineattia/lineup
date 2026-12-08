/**
 * Every copy module (`**\/copy.ts`) in both languages: the same keys in French and English,
 * French typography in French (a typographic apostrophe, a narrow no-break space before
 * ? ! : ;), and English typography in English (a typographic apostrophe, no space before
 * ? ! : ;). Functions are called with sample arguments so their sentences are checked too.
 */

import { describe, expect, it } from 'vitest';
import { tablesOf, type Language } from './i18n';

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
    for (const key of Object.keys(value)) strings((value as Record<string, unknown>)[key], `${path}.${key}`, out);
  }
}

/** Every key path of a table, with what it holds: "a.b: string", "a.c: function/2". */
function shape(value: unknown, path: string, out: string[]): void {
  if (typeof value === 'function') {
    out.push(`${path}: function/${(value as (...args: unknown[]) => unknown).length}`);
  } else if (value && typeof value === 'object' && !Array.isArray(value)) {
    for (const key of Object.keys(value)) shape((value as Record<string, unknown>)[key], `${path}.${key}`, out);
  } else {
    out.push(`${path}: ${Array.isArray(value) ? `array/${value.length}` : typeof value}`);
  }
}

interface Table {
  name: string;
  tables: Record<Language, object>;
}

const localizedTables: Table[] = [];
const plain: string[] = [];
const all: Record<Language, [string, string][]> = { fr: [], en: [] };

for (const [file, exports] of Object.entries(modules)) {
  for (const [name, value] of Object.entries(exports)) {
    const tables = tablesOf(value);
    if (tables) {
      localizedTables.push({ name: `${file}:${name}`, tables });
      strings(tables.fr, `${file}:${name}`, all.fr);
      strings(tables.en, `${file}:${name}`, all.en);
    } else if (value && typeof value === 'object') {
      plain.push(`${file}:${name}`);
    }
  }
}

describe('copy modules', () => {
  it('are found', () => {
    expect(Object.keys(modules).length).toBeGreaterThan(10);
    expect(all.fr.length).toBeGreaterThan(100);
  });

  it('are all localized', () => {
    expect(plain).toEqual([]);
  });

  it('have the same keys in French and English', () => {
    const mismatches = localizedTables.flatMap(({ name, tables }) => {
      const fr: string[] = [];
      const en: string[] = [];
      shape(tables.fr, name, fr);
      shape(tables.en, name, en);
      return [...fr.filter((key) => !en.includes(key)).map((key) => `fr only: ${key}`), ...en.filter((key) => !fr.includes(key)).map((key) => `en only: ${key}`)];
    });
    expect(mismatches).toEqual([]);
  });

  it('use the typographic apostrophe', () => {
    const wrong = [...all.fr, ...all.en].filter(([, text]) => /[A-Za-zÀ-ÿ]'[A-Za-zÀ-ÿ]/.test(text));
    expect(wrong).toEqual([]);
  });

  it('put a narrow no-break space before ? ! : ; in French', () => {
    // A URL or a time ("hub://pair?host", "14:32") has no space before its sign at all.
    const wrong = all.fr.filter(([, text]) => /[  ][?!:;]/.test(text));
    expect(wrong).toEqual([]);
  });

  it('put no space before ? ! : ; in English', () => {
    const wrong = all.en.filter(([, text]) => /[   ][?!:;]/.test(text));
    expect(wrong).toEqual([]);
  });

  it('leave no French in English', () => {
    const wrong = all.en.filter(([, text]) => /[àâçéèêëîïôûùœ«»]/i.test(text));
    expect(wrong).toEqual([]);
  });
});
