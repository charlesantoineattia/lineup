/**
 * The app's language: French, English, Spanish or Simplified Chinese. The choice made in Réglages on this device wins;
 * without one, the hub's own language (the first of `GET /about`'s `languages`, the
 * `LANGUAGE` setting the setup writes); before the hub has answered, the browser's.
 *
 * Every copy module keeps one table per language and exports `localized({ fr, en, es, zh })`: an
 * object that reads the current language's table at each access, so screens keep writing
 * `nightCopy.portrait.title`. `AboutProvider` draws the app again when the language changes.
 * The other tables are typed `typeof fr`, so a key missing in one language does not compile
 * (and `copy.test.ts` checks it again at run time).
 */

import { aboutStore } from './assistant';
import { localValue } from './localValue';

export type Language = 'fr' | 'en' | 'es' | 'zh';

export const LANGUAGES: readonly Language[] = ['fr', 'en', 'es', 'zh'];

/** Each language in its own words, for the picker. */
export const LANGUAGE_NAMES: Record<Language, string> = { fr: 'Français', en: 'English', es: 'Español', zh: '简体中文' };

/** The locale of a language when the browser names none of its own. */
const USUAL_LOCALE: Record<Language, string> = { fr: 'fr-FR', en: 'en-GB', es: 'es-ES', zh: 'zh-CN' };

/** A BCP 47 tag ("fr-CA", "en", "zh-Hans-CN") as a language the app speaks, or null. */
export function supported(tag: string | null | undefined): Language | null {
  const base = tag?.trim().slice(0, 2).toLowerCase();
  return (LANGUAGES as readonly string[]).includes(base ?? '') ? (base as Language) : null;
}

/** The language chosen in Réglages on this device; null follows the hub. */
export const languageChoice = localValue<Language | null>('lineup.language.v1', null, (raw) =>
  typeof raw === 'string' ? supported(raw) : null,
);

/** The hub's own language, once `/about` answered with one the app speaks. */
export function hubLanguage(): Language | null {
  return supported(aboutStore.get().languages[0]);
}

function browserTags(): readonly string[] {
  if (typeof navigator === 'undefined') return [];
  return navigator.languages?.length ? navigator.languages : navigator.language ? [navigator.language] : [];
}

/** The first of the browser's languages the app speaks; English otherwise. */
export function browserLanguage(): Language {
  for (const tag of browserTags()) {
    const language = supported(tag);
    if (language) return language;
  }
  return 'en';
}

export function language(): Language {
  return languageChoice.get() ?? hubLanguage() ?? browserLanguage();
}

/**
 * The locale for dates and numbers: the browser's own tag when it is in the app's language
 * ("en-US" keeps its 12-hour clock), else the language's usual one.
 */
export function locale(): string {
  const current = language();
  return browserTags().find((tag) => supported(tag) === current) ?? USUAL_LOCALE[current];
}

/** The current language, re-rendering when the choice or the hub's language changes. */
export function useLanguage(): Language {
  languageChoice.use();
  aboutStore.use();
  return language();
}

const TABLES = Symbol('lineup.copy.tables');

/**
 * One object for every language: each property is read from the current language's table
 * when it is accessed, so a screen never keeps the words of another language. Never copy a
 * part of it into a module-level constant: that freezes the language of the first read.
 */
export function localized<T extends object>(tables: Record<Language, T>): T {
  const current = () => tables[language()];
  return new Proxy(tables.fr, {
    get: (_target, key) => (key === TABLES ? tables : Reflect.get(current(), key)),
    has: (_target, key) => Reflect.has(current(), key),
    ownKeys: () => Reflect.ownKeys(current()),
    getOwnPropertyDescriptor: (_target, key) => Reflect.getOwnPropertyDescriptor(current(), key),
  });
}

/** The tables behind a `localized()` object (for the tests), or undefined. */
export function tablesOf(value: unknown): Record<Language, object> | undefined {
  if (!value || typeof value !== 'object') return undefined;
  return (value as { [TABLES]?: Record<Language, object> })[TABLES];
}

const pluralRules = new Map<Language, Intl.PluralRules>();

function pluralCategory(language: Language, n: number): Intl.LDMLPluralRule {
  let rules = pluralRules.get(language);
  if (!rules) {
    rules = new Intl.PluralRules(language);
    pluralRules.set(language, rules);
  }
  return rules.select(Math.abs(n));
}

/** French: one for 0 and 1 ("0 jour", "1 jour", "2 jours"). */
export const pluralFr = (n: number, one: string, other: string): string =>
  pluralCategory('fr', n) === 'one' ? one : other;

/** English: one for 1 only ("0 days", "1 day", "2 days"). */
export const pluralEn = (n: number, one: string, other: string): string =>
  pluralCategory('en', n) === 'one' ? one : other;

/** Spanish: one for 1 only ("0 días", "1 día", "2 días"). */
export const pluralEs = (n: number, one: string, other: string): string =>
  pluralCategory('es', n) === 'one' ? one : other;

/** Words in a list, "a, b et c" / "a, b and c" (`type: 'disjunction'` for "ou" / "or"). */
export function listOf(items: readonly string[], type: 'conjunction' | 'disjunction' = 'conjunction'): string {
  return new Intl.ListFormat(locale(), { type }).format(items);
}

/** Text compared as people read it, in the app's language. */
export function compareText(a: string, b: string, options?: Intl.CollatorOptions): number {
  return a.localeCompare(b, language(), options);
}
