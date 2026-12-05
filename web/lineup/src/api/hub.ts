/**
 * The app's one `HubClient`, bound to the stored device token. A `401` on an authenticated
 * call is reported to whoever registered with `onUnauthorized` (the session provider).
 */

import { tokenStore } from '../auth/tokenStore';
import { HubClient } from './client';
import type { HubError } from './errors';

type UnauthorizedListener = (error: HubError) => void;
const unauthorizedListeners = new Set<UnauthorizedListener>();

export const hub = new HubClient({
  getToken: () => tokenStore.token(),
  onUnauthorized: (error) => {
    for (const listener of unauthorizedListeners) listener(error);
  },
});

export function onUnauthorized(listener: UnauthorizedListener): () => void {
  unauthorizedListeners.add(listener);
  return () => unauthorizedListeners.delete(listener);
}
