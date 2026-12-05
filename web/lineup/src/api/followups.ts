/**
 * The emails the assistant follows up (the follow-ups of docs/hub-api.md, `hub_followups.py`). The
 * writes are safe to repeat and take no `If-Match`; `404` when the hub keeps no follow-ups.
 */

import { queryOptions } from '@tanstack/react-query';
import type { HubClient } from './client';
import type { Space } from './types';

export type FollowUpStatus = 'waiting_send' | 'waiting_reply' | 'asked' | 'answered' | 'drafted' | 'dropped';

export const CLOSED_STATUSES: readonly string[] = ['answered', 'drafted', 'dropped'];

export interface FollowUp {
  id: string;
  /** The one address watched, lower case. */
  to: string;
  name: string | null;
  /** As in the draft: from an email, shown as text only. */
  subject: string;
  status: FollowUpStatus;
  days: number;
  created_at: string;
  sent_at: string | null;
  account: string | null;
  /** The local day the user is asked, once sent: `YYYY-MM-DD`. */
  due: string | null;
  asked_at: string | null;
  closed_at: string | null;
  space: Space;
}

export interface FollowUpSettings {
  enabled: boolean;
  default_days: number;
}

export const FOLLOWUP_DAYS = { min: 1, max: 30 } as const;

/** Exactly one change per call. */
export type FollowUpChange = { days: number } | { due: string } | { status: 'dropped' };

const followUpPath = (id: string) => `/followups/${encodeURIComponent(id)}`;

export function followUpsQuery(client: HubClient) {
  return queryOptions({
    queryKey: ['followups'] as const,
    queryFn: () => client.request<{ followups: FollowUp[] }>('/followups'),
  });
}

export function followUpSettingsQuery(client: HubClient) {
  return queryOptions({
    queryKey: ['followups', 'settings'] as const,
    queryFn: () => client.request<FollowUpSettings>('/followups/settings'),
  });
}

/** A key left out keeps its value. */
export function updateFollowUpSettings(client: HubClient, change: Partial<FollowUpSettings>) {
  return client.request<FollowUpSettings>('/followups/settings', { method: 'PUT', body: change });
}

export function changeFollowUp(client: HubClient, id: string, change: FollowUpChange) {
  return client.request<{ followup: FollowUp }>(followUpPath(id), { method: 'PATCH', body: change });
}
