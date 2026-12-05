/**
 * "Confier à Claude" (docs/hub-api.md §6.2): the server's draft of a handoff about a dev item,
 * the note it becomes, and sending that note to the assistant. Only the fields this flow reads are typed.
 */

import { newIdempotencyKey, type HubClient } from './client';
import type { Space } from './types';

export type DraftKind = 'pr' | 'build' | 'review' | 'reminder' | 'session';
export type DraftMode = 'fix' | 'review' | 'diagnose' | 'continue';
export type HandoffScope = 'read' | 'review' | 'edit' | 'push';

export interface DraftRequest {
  about: { kind: DraftKind; id: string };
  mode: DraftMode;
  for?: string;
  scope?: HandoffScope;
}

export interface HandoffDraft {
  title: string;
  repo: string | null;
  branch: string | null;
  pr?: string | null;
  goal: string;
  where_it_stands: string;
  next_steps: string;
  prompt: string;
}

export interface NewHandoff {
  title: string;
  repo?: string | null;
  branch?: string | null;
  goal: string;
  where_it_stands?: string;
  next_steps: string;
  for?: string;
  space?: Space;
  scope?: HandoffScope;
  pr?: string | null;
  run?: 'now';
}

/** The part of a `Handoff` (§6.2) this flow needs. */
export interface CreatedHandoff {
  id: string;
  rev: string;
  title: string;
  repo: string | null;
  assistant_job: string | null;
}

export function draftHandoff(client: HubClient, request: DraftRequest) {
  return client.request<HandoffDraft>('/handoffs/draft', { method: 'POST', body: request, idempotencyKey: false });
}

export function createHandoff(client: HubClient, handoff: NewHandoff, key = newIdempotencyKey()) {
  return client.request<{ handoff: CreatedHandoff }>('/handoffs', { method: 'POST', body: handoff, idempotencyKey: key });
}

export function sendHandoffToAssistant(client: HubClient, id: string, rev: string, key = newIdempotencyKey()) {
  return client.request<{ handoff: CreatedHandoff; job: string; started: boolean }>(
    `/handoffs/${encodeURIComponent(id)}/assistant`,
    { method: 'POST', ifMatch: rev, idempotencyKey: key },
  );
}
