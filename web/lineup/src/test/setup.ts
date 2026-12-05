import '@testing-library/jest-dom/vitest';
import { cleanup } from '@testing-library/react';
import { afterEach, beforeEach } from 'vitest';
import { tokenStore } from '../auth/tokenStore';
import { aboutStore } from '../shared/assistant';

// Tests name the assistant as a server would, so the copy that names it is checked too.
beforeEach(() => {
  aboutStore.set({ assistant_name: 'Sam', languages: ['fr', 'en'] });
});

afterEach(() => {
  cleanup();
  window.localStorage.clear();
  tokenStore.reset();
});

// jsdom has no matchMedia.
if (!window.matchMedia) {
  window.matchMedia = (query: string) =>
    ({
      matches: false,
      media: query,
      onchange: null,
      addEventListener: () => undefined,
      removeEventListener: () => undefined,
      addListener: () => undefined,
      removeListener: () => undefined,
      dispatchEvent: () => false,
    }) as MediaQueryList;
}
