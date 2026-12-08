/**
 * The optional features of the hub (`GET /features`, `PUT /features/{name}`, docs/hub-api.md
 * §2.5): which are on, which the app may switch, and what the others need on the server.
 */

import { queryOptions } from '@tanstack/react-query';
import type { Feature } from './about';
import { language } from '../shared/i18n';
import type { HubClient } from './client';

/** The hub's name of a feature where the web app's differs (`/about` lists both). */
export function hubFeatureName(feature: Feature): string {
  return feature === 'knowledge' ? 'kb' : feature;
}

export interface FeatureState {
  name: string;
  /** In the app's language (`?lang=`). */
  label: string;
  setting: string;
  on: boolean;
  default: boolean;
  /** In `GET /about` now. */
  served: boolean;
  switchable: boolean;
  /** What to set up on the server when the app cannot turn it on. */
  missing: string | null;
  /** Part of the change waits for the server's next start. */
  restart_needed: boolean;
  /**
   * Where it is turned on and off once set up: this list, each device's notification settings
   * (push) or the server's settings. Absent from a hub that predates it.
   */
  set_in?: 'app' | 'device' | 'server';
  /** What it does, in one line. This one and the three below are absent from an older hub. */
  description?: string | null;
  /** The setup's group it belongs to (`feature_groups.py`), and that group's name. */
  group?: string | null;
  group_label?: string | null;
  /** Its page under docs/ (`meals.md`). */
  doc?: string | null;
}

/** One thing chosen at setup that still needs an account, a key or a login (§2.6). */
export interface ToConnect {
  key: string;
  label: string;
  group: string;
  group_label: string;
  wizard: string | null;
  doc: string;
}

export function featuresQuery(client: HubClient) {
  const lang = language();
  return queryOptions({
    queryKey: ['features', lang] as const,
    queryFn: () => client.request<{ features: FeatureState[] }>('/features', { query: { lang } }),
  });
}

/** `GET /to-connect`; a hub that predates it answers 404, which shows nothing. */
export function toConnectQuery(client: HubClient) {
  const lang = language();
  return queryOptions({
    queryKey: ['to-connect', lang] as const,
    queryFn: () => client.request<{ count: number; items: ToConnect[] }>('/to-connect', { query: { lang } }),
    retry: false,
  });
}

export async function switchFeature(client: HubClient, name: string, on: boolean): Promise<FeatureState> {
  const answer = await client.request<{ feature: FeatureState }>(`/features/${encodeURIComponent(name)}`, {
    method: 'PUT',
    query: { lang: language() },
    body: { on },
  });
  return answer.feature;
}
