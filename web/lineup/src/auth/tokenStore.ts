/**
 * Where this browser keeps its device token: `localStorage`, key `lineup.session.v1`.
 *
 * Why localStorage: the token must be readable synchronously by the request helper, and
 * IndexedDB would protect it no better: both are scoped to the origin and readable by any
 * script running on it. The risk is therefore an XSS on any page of the hub's origin, which
 * the strict CSP the server sends with the app (`script-src 'self'`, no inline script)
 * keeps small. The token is never put in a URL, a cookie or a log, and "Déconnecter" or a
 * `401` erases it. Cookies were not used: an HttpOnly cookie would need the server to
 * authenticate the hub API by cookie too, and with it CSRF defences.
 */

import type { Device } from '../api/devices';

export interface StoredSession {
  token: string;
  device: Device;
}

const KEY = 'lineup.session.v1';

type Listener = (session: StoredSession | null) => void;
const listeners = new Set<Listener>();
let current: StoredSession | null | undefined;

function read(): StoredSession | null {
  try {
    const raw = window.localStorage.getItem(KEY);
    if (!raw) return null;
    const value = JSON.parse(raw) as Partial<StoredSession>;
    if (typeof value.token !== 'string' || !value.token || typeof value.device !== 'object' || !value.device) {
      return null;
    }
    return { token: value.token, device: value.device };
  } catch {
    return null;
  }
}

export const tokenStore = {
  get(): StoredSession | null {
    if (current === undefined) current = read();
    return current;
  },

  token(): string | null {
    return tokenStore.get()?.token ?? null;
  },

  set(session: StoredSession | null): void {
    current = session;
    try {
      if (session) window.localStorage.setItem(KEY, JSON.stringify(session));
      else window.localStorage.removeItem(KEY);
    } catch {
      // Storage refused (private window, quota): the session lives until the tab closes.
    }
    for (const listener of listeners) listener(session);
  },

  subscribe(listener: Listener): () => void {
    listeners.add(listener);
    return () => listeners.delete(listener);
  },

  /** Tests only: forget the in-memory copy so the next read goes to storage. */
  reset(): void {
    current = undefined;
  },
};
