/**
 * What the assistant thought about at night (docs/hub-api.md §22, `hub_dreams.py`): the
 * nights that left something, newest first, each with its dream, its proposal apart, the facts
 * it would keep and the idea of the morning after. A write answers the night as it is now.
 */

import { queryOptions } from '@tanstack/react-query';
import type { HubClient } from './client';

export type Answer = 'kept' | 'dropped';

export interface NightFact {
  id: string;
  text: string;
  answer: Answer | null;
}

export interface NightIdea {
  morning: string;
  text: string;
  told_at: string | null;
  taken: boolean | null;
  answer: Answer | null;
}

export interface Night {
  night: string;
  text: string | null;
  proposal: string | null;
  told_at: string | null;
  answer: Answer | null;
  facts: NightFact[];
  idea: NightIdea | null;
}

export interface Dreams {
  today: string;
  last_night: Night | null;
  nights: Night[];
  ideas: boolean;
}

export const DREAM_DAYS = 30;

export function dreamsQuery(client: HubClient, days = DREAM_DAYS) {
  return queryOptions({
    queryKey: ['dreams', days] as const,
    queryFn: () => client.request<Dreams>('/dreams', { query: { days } }),
  });
}

const nightPath = (night: string) => `/dreams/${encodeURIComponent(night)}`;

export function answerDream(client: HubClient, night: string, answer: Answer) {
  return client.request<{ night: Night }>(`${nightPath(night)}/answer`, { method: 'POST', body: { answer } });
}

/** `kept`: the memory remembers it, with its own guards; `dropped`: never asked again. */
export function answerFact(client: HubClient, night: string, id: string, answer: Answer) {
  return client.request<{ night: Night }>(`${nightPath(night)}/facts/${encodeURIComponent(id)}`, {
    method: 'POST',
    body: { answer },
  });
}

export function answerIdea(client: HubClient, night: string, answer: Answer) {
  return client.request<{ night: Night }>(`${nightPath(night)}/idea`, { method: 'POST', body: { answer } });
}
