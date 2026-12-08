/** Pairing and devices (docs/hub-api.md §2.2, §2.3). */

import type { HubClient } from './client';
import type { Instant } from './types';

export type Platform = 'ios' | 'macos' | 'windows' | 'linux';
export type DeviceKind = 'app' | 'uploader';

export interface Device {
  id: string;
  name: string;
  kind: DeviceKind;
  platform: Platform;
  machine: string | null;
  app_version: string | null;
  created_at: Instant;
  last_seen_at: Instant | null;
  revoked_at: Instant | null;
  paired_by: string | null;
  push?: { registered: boolean; environment: string | null };
  /** `web` when paired from a browser (§2.6); absent from an older hub. */
  client?: 'web' | 'native';
  /** Paired with a code from the assistant or a trusted iPhone or Mac. */
  trusted?: boolean;
  /** How many passkeys the device enrolled. */
  passkeys?: number;
  is_me?: boolean;
}

export interface PairRequest {
  code: string;
  /** 1 to 60 characters. */
  name?: string;
  platform: Platform;
  /** The computer's sync name (`windows`, `mac`), `null` for none. */
  machine?: string | null;
  app_version?: string;
  /** Always `web` here: a browser is a web device whatever it says (§2.6). */
  client?: 'web';
}

export interface PairResponse {
  device: Device;
  token: string;
}

/** `POST /devices/pair`: no token, rate limited; a wrong, used or expired code is a 404. */
export function pairDevice(client: HubClient, body: PairRequest): Promise<PairResponse> {
  return client.request<PairResponse>('/devices/pair', {
    method: 'POST',
    body,
    auth: false,
    idempotencyKey: false,
  });
}

/** `GET /devices/me`. */
export async function getMe(client: HubClient): Promise<Device> {
  return (await client.request<{ device: Device }>('/devices/me')).device;
}

/** `GET /devices`. */
export async function listDevices(client: HubClient): Promise<Device[]> {
  return (await client.request<{ devices: Device[] }>('/devices')).devices;
}

/** `DELETE /devices/{id}`: deleting oneself unpairs (the token stops working at once). */
export function revokeDevice(client: HubClient, id: string, cascade = false): Promise<void> {
  return client.request<void>(`/devices/${encodeURIComponent(id)}`, {
    method: 'DELETE',
    query: cascade ? { cascade: true } : undefined,
    idempotencyKey: false,
  });
}
