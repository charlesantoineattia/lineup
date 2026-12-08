/**
 * The passkey ceremonies in this browser (WebAuthn, docs/hub-api.md §2.7), and the step-up
 * token a check gives. The token lives in this tab's memory only, never in storage: a reload,
 * a sign-out or a few minutes, and the history asks for the passkey again.
 */

import type { HubClient } from '../api/client';
import {
  assertionOptions,
  checkPasskey,
  registerPasskey,
  registrationOptions,
  type CreationOptionsJSON,
  type Passkey,
  type RequestOptionsJSON,
} from '../api/passkeys';

/** The hub keeps a step-up token 5 minutes; the app lets it go a little before. */
export const STEP_UP_MS = 4.5 * 60_000;

/** Why a ceremony ended without a passkey: the person closed the browser's sheet, or it failed. */
export class PasskeyCancelled extends Error {
  constructor() {
    super('The passkey sheet was closed.');
    this.name = 'PasskeyCancelled';
  }
}

export function passkeysSupported(): boolean {
  return (
    typeof window !== 'undefined' &&
    typeof window.PublicKeyCredential === 'function' &&
    typeof navigator.credentials?.create === 'function' &&
    typeof navigator.credentials?.get === 'function'
  );
}

function bytes(text: string): ArrayBuffer {
  const base64 = text.replace(/-/g, '+').replace(/_/g, '/') + '='.repeat((4 - (text.length % 4)) % 4);
  const binary = atob(base64);
  const out = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) out[i] = binary.charCodeAt(i);
  return out.buffer;
}

function text(buffer: ArrayBuffer | null | undefined): string | null {
  if (!buffer) return null;
  let binary = '';
  for (const byte of new Uint8Array(buffer)) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

type Descriptor = { id: string; type: string; transports?: string[] };

const descriptors = (list: unknown): PublicKeyCredentialDescriptor[] | undefined =>
  Array.isArray(list)
    ? (list as Descriptor[]).map((item) => ({ ...item, id: bytes(item.id), type: 'public-key' }) as PublicKeyCredentialDescriptor)
    : undefined;

function creationOptions(json: CreationOptionsJSON): PublicKeyCredentialCreationOptions {
  return {
    ...(json as unknown as PublicKeyCredentialCreationOptions),
    challenge: bytes(json.challenge),
    user: { ...(json.user as unknown as PublicKeyCredentialUserEntity), id: bytes(json.user.id) },
    excludeCredentials: descriptors(json.excludeCredentials),
  };
}

function requestOptions(json: RequestOptionsJSON): PublicKeyCredentialRequestOptions {
  return {
    ...(json as unknown as PublicKeyCredentialRequestOptions),
    challenge: bytes(json.challenge),
    allowCredentials: descriptors(json.allowCredentials),
  };
}

/** The credential as the hub reads it (WebAuthn's JSON form). */
export function credentialJSON(credential: PublicKeyCredential): Record<string, unknown> {
  const response = credential.response as AuthenticatorAttestationResponse & AuthenticatorAssertionResponse;
  const body: Record<string, unknown> = { clientDataJSON: text(response.clientDataJSON) };
  if ('attestationObject' in response && response.attestationObject) {
    body.attestationObject = text(response.attestationObject);
    body.transports = typeof response.getTransports === 'function' ? response.getTransports() : [];
  } else {
    body.authenticatorData = text(response.authenticatorData);
    body.signature = text(response.signature);
    body.userHandle = text(response.userHandle);
  }
  return {
    id: credential.id,
    rawId: text(credential.rawId),
    type: credential.type,
    response: body,
    authenticatorAttachment: credential.authenticatorAttachment ?? undefined,
    clientExtensionResults: credential.getClientExtensionResults?.() ?? {},
  };
}

async function ceremony<T>(run: () => Promise<Credential | null>, then: (credential: PublicKeyCredential) => Promise<T>): Promise<T> {
  let credential: Credential | null;
  try {
    credential = await run();
  } catch {
    // NotAllowedError (closed, timed out), InvalidStateError, AbortError: nothing was made.
    throw new PasskeyCancelled();
  }
  if (!credential) throw new PasskeyCancelled();
  return then(credential as PublicKeyCredential);
}

/** Makes this browser's passkey, in the window right after pairing. */
export async function createPasskey(client: HubClient): Promise<Passkey> {
  const options = await registrationOptions(client);
  return ceremony(
    () => navigator.credentials.create({ publicKey: creationOptions(options) }),
    async (credential) => (await registerPasskey(client, credentialJSON(credential))).passkey,
  );
}

let stepUp: { token: string; until: number } | null = null;

/** The live step-up token, or null. */
export function currentStepUp(): string | null {
  if (stepUp && stepUp.until > Date.now()) return stepUp.token;
  stepUp = null;
  return null;
}

export function forgetStepUp(): void {
  stepUp = null;
}

/** A passkey check: Face ID, Touch ID, Windows Hello or the security key, then the token. */
export async function unlockWithPasskey(client: HubClient): Promise<string> {
  const options = await assertionOptions(client);
  const token = await ceremony(
    () => navigator.credentials.get({ publicKey: requestOptions(options) }),
    async (credential) => (await checkPasskey(client, credentialJSON(credential))).step_up,
  );
  stepUp = { token, until: Date.now() + STEP_UP_MS };
  return token;
}
