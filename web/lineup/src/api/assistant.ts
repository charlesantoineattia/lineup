/** Requests to the assistant (docs/hub-api.md §9.5): the person's own words, answered in the chat. */

import { newIdempotencyKey, type HubClient } from './client';
import type { Instant } from './types';

export interface AssistantRequest {
  id: string;
  status: 'queued' | 'running' | 'done' | 'failed';
  created_at: Instant | null;
  finished_at: Instant | null;
  /** The guides saved or changed while it ran. */
  guides: string[];
}

/** `text` and nothing else (1 to 2000 characters); 3 a minute per device. */
export function sendAssistantRequest(client: HubClient, text: string, key = newIdempotencyKey()) {
  return client.request<{ request: AssistantRequest }>('/assistant/requests', {
    method: 'POST',
    body: { text },
    idempotencyKey: key,
  });
}

/** `404` once the server restarted: stop asking. */
export function getAssistantRequest(client: HubClient, id: string) {
  return client.request<{ request: AssistantRequest }>(`/assistant/requests/${encodeURIComponent(id)}`);
}
