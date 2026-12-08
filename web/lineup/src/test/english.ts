/**
 * Helpers for the tests that draw a screen in English and check no French is left: the app
 * set to English, and a heuristic that finds French in what the screen shows (its text, and
 * the labels, titles and placeholders a screen reader or a hover shows).
 *
 * The hub's data stays as the hub sent it (fixtures are in French): pass the mocked bodies
 * as `data` and every string they hold is cut out of the screen's text before it is checked.
 */

import { aboutStore } from '../shared/assistant';
import { languageChoice } from '../shared/i18n';

/** The app in English, the hub speaking English too. */
export function inEnglish(): void {
  aboutStore.set({ ...aboutStore.get(), assistant_name: 'Sam', languages: ['en', 'fr'] });
  languageChoice.set('en');
}

const ACCENTS = /[àâçéèêëîïôûùüœæ«»]/i;

// Short French words an English sentence never holds. "a", "on", "pour", "ton", "plus",
// "car", "mon" (Monday) and the like are left out: they are English too.
const WORDS =
  /(?:^|[^\p{L}’'])(le|la|les|des|du|une|et|est|pas|avec|dans|sur|tes|ta|vos|votre|aucun|aucune|rien|demain|hier|mais|encore|tout|tous|toutes|cette|ces|il|elle|nous|vous|je|tu|ne|qui|que|quand|puis|chez|sans|depuis|jusqu|peut|fait|faire|voir|cet|leur|leurs|mes|aussi|alors|donc)(?=$|[^\p{L}’'])/iu;

/** Every string leaf of the mocked bodies, longest first. */
export function dataStrings(...bodies: unknown[]): string[] {
  const out = new Set<string>();
  const walk = (value: unknown) => {
    if (typeof value === 'string') {
      // A two-letter value ("pr") cut out of "April" would leave French-looking "il".
      if (value.trim().length > 2) out.add(value);
    } else if (Array.isArray(value)) {
      value.forEach(walk);
    } else if (value && typeof value === 'object') {
      Object.values(value).forEach(walk);
    }
  };
  bodies.forEach(walk);
  return [...out].sort((a, b) => b.length - a.length);
}

function visibleTexts(root: ParentNode): string[] {
  const texts: string[] = [];
  const walker = document.createTreeWalker(root as Node, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT);
  for (let node: Node | null = walker.currentNode; node; node = walker.nextNode()) {
    if (node.nodeType === Node.TEXT_NODE) {
      const parent = node.parentElement;
      if (parent && (parent.closest('script, style') || parent.closest('[data-hub-content]'))) continue;
      const text = node.textContent?.trim();
      if (text) texts.push(text);
    } else if (node instanceof Element) {
      if (node.closest('[data-hub-content]')) continue;
      for (const attribute of ['aria-label', 'title', 'placeholder', 'alt', 'aria-description']) {
        const value = node.getAttribute(attribute)?.trim();
        if (value) texts.push(value);
      }
      if (node instanceof HTMLInputElement && (node.type === 'button' || node.type === 'submit') && node.value) {
        texts.push(node.value);
      }
    }
  }
  return texts;
}

/**
 * The texts of `root` that still look French once the hub's data (`data`, from
 * `dataStrings`) and the strings in `allow` are cut out. An element marked
 * `data-hub-content` (a note's body, a transcript) is the user's own text and is skipped.
 */
export function frenchLeft(root: ParentNode, data: readonly string[] = [], allow: readonly string[] = []): string[] {
  const cut = [...data, ...allow].filter((s) => s.trim()).sort((a, b) => b.length - a.length);
  const found = new Set<string>();
  for (const text of visibleTexts(root)) {
    let rest = text;
    for (const piece of cut) {
      if (rest.includes(piece)) rest = rest.split(piece).join(' ');
    }
    if (ACCENTS.test(rest) || WORDS.test(rest)) found.add(text);
  }
  return [...found];
}
