/**
 * "Confier à Claude" (docs/hub-api.md §6.2): the server's proposed handoff about an item
 * (`POST /handoffs/draft`, nothing written), then the note itself (`POST /handoffs`).
 */

import { newIdempotencyKey, type HubClient } from './client';
import type { Space } from './types';

export type DraftAboutKind = 'pr' | 'build' | 'review' | 'reminder' | 'session';
export type DraftMode = 'fix' | 'review' | 'diagnose' | 'continue';
export type HandoffScope = 'read' | 'review' | 'edit' | 'push';

export interface DraftRequest {
  about: { kind: DraftAboutKind; id: string };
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

export interface CreatedHandoff {
  handoff: { id: string; title: string; space: Space };
}

export function draftHandoff(client: HubClient, request: DraftRequest): Promise<HandoffDraft> {
  return client.request<HandoffDraft>('/handoffs/draft', { method: 'POST', body: request, idempotencyKey: false });
}

/** A write that may be retried: the key is taken once and passed on every try. */
export function createHandoff(client: HubClient, handoff: NewHandoff, key = newIdempotencyKey()): Promise<CreatedHandoff> {
  return client.request<CreatedHandoff>('/handoffs', { method: 'POST', body: handoff, idempotencyKey: key });
}
