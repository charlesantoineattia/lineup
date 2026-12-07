/**
 * The optional features of the hub (`GET /features`, `PUT /features/{name}`, docs/hub-api.md
 * §2.5): which are on, which the app may switch, and what the others need on the server.
 */

import { queryOptions } from '@tanstack/react-query';
import type { Feature } from './about';
import type { HubClient } from './client';

/** The hub's name of a feature where the web app's differs (`/about` lists both). */
export function hubFeatureName(feature: Feature): string {
  return feature === 'knowledge' ? 'kb' : feature;
}

export interface FeatureState {
  name: string;
  /** In French (`?lang=fr`): the app's words are French. */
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
}

export function featuresQuery(client: HubClient) {
  return queryOptions({
    queryKey: ['features'] as const,
    queryFn: () => client.request<{ features: FeatureState[] }>('/features', { query: { lang: 'fr' } }),
  });
}

export async function switchFeature(client: HubClient, name: string, on: boolean): Promise<FeatureState> {
  const answer = await client.request<{ feature: FeatureState }>(`/features/${encodeURIComponent(name)}`, {
    method: 'PUT',
    query: { lang: 'fr' },
    body: { on },
  });
  return answer.feature;
}
