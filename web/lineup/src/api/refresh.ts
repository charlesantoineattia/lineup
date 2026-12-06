/** `POST /refresh` (docs/hub-api.md §4): asks the server to read its sources again now. */

import type { HubClient } from './client';
import type { Sources } from './types';

export type RefreshSource = 'notes' | 'github' | 'ado' | 'sessions' | 'kb';

export interface RefreshResponse {
  refreshing: RefreshSource[];
  skipped: Partial<Record<RefreshSource, string>>;
  pending: RefreshSource[];
  sources: Sources;
}

/** Without `sources`, every source; Azure DevOps may answer `skipped: pc_only` (a computer refreshes it). */
export function refreshSources(client: HubClient, sources?: RefreshSource[]): Promise<RefreshResponse> {
  return client.request<RefreshResponse>('/refresh', {
    method: 'POST',
    body: sources ? { sources } : undefined,
    idempotencyKey: false,
  });
}
