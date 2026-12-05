/**
 * Standing approvals (docs/hub-api.md, `hub_autonomy.py`): the writes the assistant makes without
 * asking. A new grant carries an `Idempotency-Key` (`201`, or `200` with the one already
 * there); `503 disabled` without the store.
 */

import { queryOptions } from '@tanstack/react-query';
import { newIdempotencyKey, type HubClient } from './client';

export type Pattern = Record<string, string>;

export interface AutonomySettings {
  enabled: boolean;
  threshold: number;
}

export const THRESHOLD = { min: 2, max: 10 } as const;

export interface StandingGrant {
  id: string;
  tool: string;
  label: string;
  pattern: Pattern;
  /** The code's sentence; the folder, list or supplier names inside are the user's. */
  rule: string;
  source: 'vote' | 'message' | 'app';
  created_at: string | null;
  uses: number;
  last_used_at: string | null;
}

export interface CountedPattern {
  tool: string;
  pattern: Pattern;
  rule: string;
  count: number;
  last_at: string | null;
  asked: boolean;
}

export interface DeclinedPattern {
  tool: string;
  pattern: Pattern;
  rule: string;
  declined_at: string | null;
}

export interface EligibleWrite {
  tool: string;
  label: string;
  pattern_keys: string[];
  available: boolean;
}

export interface Autonomy {
  settings: AutonomySettings;
  grants: StandingGrant[];
  counting: CountedPattern[];
  declined: DeclinedPattern[];
  eligible: EligibleWrite[];
}

export function autonomyQuery(client: HubClient) {
  return queryOptions({
    queryKey: ['autonomy'] as const,
    queryFn: () => client.request<Autonomy>('/autonomy'),
  });
}

/** The fields sent change, the others stay. */
export function updateAutonomySettings(client: HubClient, change: Partial<AutonomySettings>) {
  return client.request<AutonomySettings>('/autonomy/settings', { method: 'PUT', body: change });
}

export function grantStanding(client: HubClient, tool: string, pattern: Pattern, key = newIdempotencyKey()) {
  return client.request<{ grant: StandingGrant }>('/autonomy/grants', {
    method: 'POST',
    body: { tool, pattern },
    idempotencyKey: key,
  });
}

/** The assistant asks every time again, and never asks about that pattern again. */
export function revokeStanding(client: HubClient, id: string) {
  return client.request<void>(`/autonomy/grants/${encodeURIComponent(id)}`, { method: 'DELETE' });
}

/** One key per tool and pattern, whatever the order of the pattern's keys. */
export function patternKey(tool: string, pattern: Pattern): string {
  return [tool, ...Object.keys(pattern).sort().map((key) => `${key}=${pattern[key]}`)].join('\u001f');
}
