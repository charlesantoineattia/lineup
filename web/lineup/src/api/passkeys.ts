/**
 * Passkeys (docs/hub-api.md §2.6): this browser's lock on the position history. Enrolled
 * only in the minutes after pairing; a check gives a step-up token the history route asks for.
 */

import type { HubClient } from './client';

export interface Passkey {
  id: string;
  device: string;
  device_name: string;
  rp_id: string;
  backed_up: boolean;
  created_at: string;
  last_used_at: string | null;
}

export interface PasskeyStatus {
  client: 'web' | 'native';
  trusted: boolean;
  /** A passkey can be made or checked here: a browser, on a domain name. */
  available: boolean;
  /** Why not: the hub is reached by an IP address, or misses py_webauthn. */
  reason: 'needs_domain' | 'unavailable' | null;
  rp_id: string | null;
  /** Until when this browser, just paired, may enroll its passkey. */
  enroll_until: string | null;
  passkeys: Passkey[];
  step_up: boolean;
}

/** The server's options as JSON (base64url strings where WebAuthn wants bytes). */
export type CreationOptionsJSON = Record<string, unknown> & { challenge: string; user: { id: string } };
export type RequestOptionsJSON = Record<string, unknown> & { challenge: string };

export const getPasskeyStatus = (client: HubClient) =>
  client.request<PasskeyStatus>('/passkeys/me', { etag: false });

export const listPasskeys = async (client: HubClient) =>
  (await client.request<{ passkeys: Passkey[] }>('/passkeys', { etag: false })).passkeys;

export const deletePasskey = (client: HubClient, id: string) =>
  client.request<void>(`/passkeys/${encodeURIComponent(id)}`, { method: 'DELETE', idempotencyKey: false });

/** The person went on without a passkey: the hub closes this browser's window now. */
export const skipEnrollment = (client: HubClient) =>
  client.request<void>('/passkeys/enrollment', { method: 'DELETE', idempotencyKey: false });

export const registrationOptions = async (client: HubClient) =>
  (await client.request<{ options: CreationOptionsJSON }>('/passkeys/registration-options', { method: 'POST', idempotencyKey: false })).options;

export const registerPasskey = (client: HubClient, credential: unknown) =>
  client.request<{ passkey: Passkey }>('/passkeys', { method: 'POST', body: { credential }, idempotencyKey: false });

export const assertionOptions = async (client: HubClient) =>
  (await client.request<{ options: RequestOptionsJSON }>('/passkeys/assertion-options', { method: 'POST', idempotencyKey: false })).options;

export const checkPasskey = (client: HubClient, credential: unknown) =>
  client.request<{ step_up: string; expires_at: string }>('/passkeys/step-up', {
    method: 'POST',
    body: { credential },
    idempotencyKey: false,
  });
