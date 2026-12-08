/**
 * A browser with WebAuthn for the tests: `navigator.credentials.create` and `.get` are mocks
 * answering a credential shaped as a real one (ArrayBuffers), and `PublicKeyCredential` exists.
 */

import { vi } from 'vitest';

export const bytesOf = (text: string): ArrayBuffer => new TextEncoder().encode(text).buffer as ArrayBuffer;

/** base64url without padding, as the hub reads and writes it. */
export const b64url = (text: string): string => btoa(text).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

export const decoded = (buffer: unknown): string => new TextDecoder().decode(buffer as ArrayBuffer);

export function attestation(id = 'credential-1') {
  return {
    id: b64url(id),
    rawId: bytesOf(id),
    type: 'public-key',
    authenticatorAttachment: 'platform',
    response: {
      clientDataJSON: bytesOf('{"type":"webauthn.create"}'),
      attestationObject: bytesOf('attestation'),
      getTransports: () => ['internal', 'hybrid'],
    },
    getClientExtensionResults: () => ({}),
  };
}

export function assertion(id = 'credential-1') {
  return {
    id: b64url(id),
    rawId: bytesOf(id),
    type: 'public-key',
    authenticatorAttachment: 'platform',
    response: {
      clientDataJSON: bytesOf('{"type":"webauthn.get"}'),
      authenticatorData: bytesOf('auth-data'),
      signature: bytesOf('signature'),
      userHandle: null,
    },
    getClientExtensionResults: () => ({}),
  };
}

export interface FakeWebAuthn {
  create: ReturnType<typeof vi.fn>;
  get: ReturnType<typeof vi.fn>;
  restore: () => void;
}

export function fakeWebAuthn(): FakeWebAuthn {
  const create = vi.fn(async () => attestation());
  const get = vi.fn(async () => assertion());
  vi.stubGlobal('PublicKeyCredential', function PublicKeyCredential() {});
  Object.defineProperty(navigator, 'credentials', { value: { create, get }, configurable: true });
  return {
    create,
    get,
    restore: () => {
      Reflect.deleteProperty(navigator, 'credentials');
    },
  };
}

export const notAllowed = () => new DOMException('The operation either timed out or was not allowed.', 'NotAllowedError');
