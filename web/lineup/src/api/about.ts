/**
 * What this server is (`GET /about`, docs/lineup-web.md): the assistant's name, the
 * languages it speaks, and the parts of the hub it offers. A server without the route
 * answers `404`: the app then keeps its defaults and shows every feature. A feature the
 * user turned off (docs/hub-api.md §2.5) is not listed: every screen, row, card and verb of
 * it checks `offers()`. A demo or mock hub leaves `features` out to show everything.
 */

import type { HubClient } from './client';

/** The parts of the app that need a part of the server some servers leave out. */
export const FEATURES = [
  'dev',
  'reminders',
  'handoffs',
  'sessions',
  'knowledge',
  'tasks',
  'guides',
  'meals',
  'requests',
  'jobs',
  'followups',
  'sentinel',
  'autonomy',
  'chat',
  'portrait',
  'dreams',
  'location',
  // Choosing the main chats in Réglages (`/main-channels`).
  'main_channels',
] as const;

export type Feature = (typeof FEATURES)[number];

export interface About {
  assistant_name: string;
  /** BCP 47 codes, the server's own language first: the app speaks it unless the device chose. */
  languages: string[];
  /** Absent: every feature. */
  features?: string[];
}

export function getAbout(client: HubClient): Promise<About> {
  return client.request<About>('/about');
}
