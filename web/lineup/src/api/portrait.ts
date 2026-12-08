/**
 * What the assistant learned about the user (docs/hub-api.md §21, `hub_portrait.py`): the
 * portrait the night writes, line by line, the memory's facts, the facts a night would keep,
 * and how well the night guesses the user's days. Every write answers the whole `Portrait`.
 */

import { queryOptions } from '@tanstack/react-query';
import type { HubClient } from './client';

export interface PortraitLine {
  id: string;
  text: string;
}

export interface PortraitSection {
  title: string | null;
  items: PortraitLine[];
}

export interface AdoptedPortrait {
  since: string | null;
  rev: string;
  sections: PortraitSection[];
}

export interface WaitingPortrait {
  night: string | null;
  what_moved: string | null;
  rev: string;
  sections: PortraitSection[];
}

export interface MemoryFact {
  id: string;
  text: string;
  since: string | null;
  until: string | null;
}

export interface FactToKeep {
  id: string;
  night: string;
  text: string;
}

export interface Guess {
  what: string;
  confidence: number;
}

export interface CheckedGuess extends Guess {
  day: string;
  came_true: boolean | null;
}

export interface Guesses {
  days: number;
  checked: number;
  came_true: number;
  sure_checked: number;
  sure_came_true: number;
  sure_from: number;
  told_in_the_briefing: boolean;
  today: Guess[];
  recent: CheckedGuess[];
}

export interface Portrait {
  portrait: { adopted: AdoptedPortrait | null; waiting: WaitingPortrait | null } | null;
  memory: { facts: MemoryFact[]; unavailable: boolean } | null;
  to_keep: FactToKeep[];
  guesses: Guesses | null;
}

export function portraitQuery(client: HubClient) {
  return queryOptions({
    queryKey: ['portrait'] as const,
    queryFn: () => client.request<Portrait>('/portrait'),
  });
}

/** The waiting portrait the screen showed whole (`rev`), with lines dropped or reworded. */
export function adoptPortrait(client: HubClient, rev: string, drop: string[], edits: Record<string, string>) {
  const body: Record<string, unknown> = { rev };
  if (drop.length > 0) body.drop = drop;
  if (Object.keys(edits).length > 0) body.edits = edits;
  return client.request<Portrait>('/portrait/adopt', { method: 'POST', body });
}

export function dropWaitingPortrait(client: HubClient, rev: string) {
  return client.request<Portrait>('/portrait/drop', { method: 'POST', body: { rev } });
}

export function forgetAdoptedPortrait(client: HubClient) {
  return client.request<Portrait>('/portrait/adopted', { method: 'DELETE' });
}

export function rewordPortraitLine(client: HubClient, id: string, text: string) {
  return client.request<Portrait>(`/portrait/items/${encodeURIComponent(id)}`, { method: 'PATCH', body: { text } });
}

export function forgetPortraitLine(client: HubClient, id: string) {
  return client.request<Portrait>(`/portrait/items/${encodeURIComponent(id)}`, { method: 'DELETE' });
}

export function rewordFact(client: HubClient, id: string, text: string) {
  return client.request<Portrait>(`/portrait/facts/${encodeURIComponent(id)}`, { method: 'PATCH', body: { text } });
}

export function forgetFact(client: HubClient, id: string) {
  return client.request<Portrait>(`/portrait/facts/${encodeURIComponent(id)}`, { method: 'DELETE' });
}
