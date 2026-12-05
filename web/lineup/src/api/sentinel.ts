/**
 * The home sentinel (docs/hub-api.md, `hub_sentinel.py`): its rules with their switches, the
 * latest alerts, and the devices the router saw. Writes are `PATCH` and `DELETE`, the same
 * answer on a repeat; `404` when the sentinel is off.
 */

import { queryOptions } from '@tanstack/react-query';
import type { HubClient } from './client';

export type SentinelMissing = 'router' | 'netatmo' | 'presence' | 'nuki_or_netatmo';

export interface SentinelRule {
  id: 'new_device' | 'motion_away' | 'batteries' | string;
  title: string;
  enabled: boolean;
  available: boolean;
  missing: SentinelMissing | null;
  every_seconds: number;
  last_check: string | null;
  /** In English, for the record. */
  last_error: string | null;
}

export interface SentinelAlert {
  id: string;
  rule: string;
  at: string;
  title: string;
  /** What the user received in the chat; may quote a device's name: text only. */
  text: string;
}

export interface SentinelOverview {
  rules: SentinelRule[];
  away: boolean | null;
  alerts: SentinelAlert[];
}

export type NetworkDeviceStatus = 'known' | 'new' | 'flagged';

export interface NetworkDevice {
  mac: string;
  /** The box's, written by the device's owner: text only. */
  name: string;
  /** The user's own name for it. */
  label: string | null;
  connection: 'wifi' | 'guest_wifi' | 'ethernet' | null;
  ip: string | null;
  first_seen: string | null;
  last_seen: string | null;
  status: NetworkDeviceStatus;
  baseline: boolean;
}

export const LABEL_LIMIT = 60;

const devicePath = (mac: string) => `/sentinel/devices/${encodeURIComponent(mac)}`;

export function sentinelQuery(client: HubClient) {
  return queryOptions({
    queryKey: ['sentinel'] as const,
    queryFn: () => client.request<SentinelOverview>('/sentinel'),
  });
}

export function sentinelDevicesQuery(client: HubClient) {
  return queryOptions({
    queryKey: ['sentinel', 'devices'] as const,
    queryFn: () => client.request<{ devices: NetworkDevice[] }>('/sentinel/devices'),
  });
}

export function setSentinelRule(client: HubClient, id: string, enabled: boolean) {
  return client.request<{ rule: SentinelRule }>(`/sentinel/rules/${encodeURIComponent(id)}`, {
    method: 'PATCH',
    body: { enabled },
  });
}

/** `label: ""` clears it. */
export function updateNetworkDevice(client: HubClient, mac: string, change: { status?: 'known' | 'flagged'; label?: string }) {
  return client.request<{ device: NetworkDevice }>(devicePath(mac), { method: 'PATCH', body: change });
}

/** Its next sighting is a new device again. */
export function forgetNetworkDevice(client: HubClient, mac: string) {
  return client.request<void>(devicePath(mac), { method: 'DELETE' });
}
