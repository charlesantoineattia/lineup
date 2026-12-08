import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { HubClient } from '../../api/client';
import { hub } from '../../api/hub';
import { currentStepUp, forgetStepUp, passkeysSupported, unlockWithPasskey } from '../../auth/passkey';
import { fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn } from '../../test/renderApp';
import { b64url, fakeWebAuthn } from '../../test/webauthn';

afterEach(() => {
  vi.unstubAllGlobals();
  vi.useRealTimers();
  forgetStepUp();
});

const passkeys = [
  {
    id: 'pk_1',
    device: fixtures.devicePair.device.id,
    device_name: 'PC',
    rp_id: 'lineup.example.com',
    backed_up: true,
    created_at: '2026-11-20T09:00:00Z',
    last_used_at: '2026-11-25T18:00:00Z',
  },
  {
    id: 'pk_2',
    device: 'd_00000002',
    device_name: 'MacBook',
    rp_id: 'lineup.example.com',
    backed_up: false,
    created_at: '2026-11-24T09:00:00Z',
    last_used_at: null,
  },
];

describe('Réglages › Clés d’accès', () => {
  it('lists every browser’s passkey and removes one after a question', async () => {
    signIn();
    let listed = passkeys;
    const calls = mockFetch({
      'GET /hub/v1/overview': { body: fixtures.overview },
      'GET /hub/v1/passkeys': () => ({ body: { passkeys: listed } }),
      'DELETE /hub/v1/passkeys/pk_2': () => {
        listed = passkeys.slice(0, 1);
        return { status: 204 };
      },
    });
    renderApp('/settings');
    const section = await screen.findByTestId('passkeys');
    expect(await within(section).findByText('Ce navigateur')).toBeInTheDocument();
    expect(section.textContent).toContain('MacBook');
    expect(section.textContent).toContain('jamais utilisée');
    expect(section.textContent).toContain('Supprimer un appareil supprime ses clés.');

    await userEvent.click(within(section).getByRole('button', { name: 'Supprimer la clé d’accès de MacBook' }));
    const confirm = screen.getByRole('alertdialog');
    expect(confirm.textContent).toContain('Ce navigateur n’ouvrira plus l’historique des positions.');
    await userEvent.click(within(confirm).getByRole('button', { name: 'Supprimer' }));
    await waitFor(() => expect(section.textContent).not.toContain('MacBook'));
    expect(calls.filter((call) => call.method === 'DELETE').map((call) => call.path)).toEqual(['/hub/v1/passkeys/pk_2']);
  });

  it('shows nothing on a hub without passkeys', async () => {
    signIn();
    mockFetch({ 'GET /hub/v1/overview': { body: fixtures.overview } });
    renderApp('/settings');
    expect(await screen.findByRole('heading', { name: 'Réglages' })).toBeInTheDocument();
    await waitFor(() => expect(screen.queryByTestId('passkeys')).toBeNull());
  });
});

describe('the step-up token', () => {
  const client = () => new HubClient({ getToken: () => 'hub_token' });

  it('lives in memory a little less than the hub keeps it', async () => {
    vi.useFakeTimers({ toFake: ['Date'] });
    const webauthn = fakeWebAuthn();
    mockFetch({
      'POST /hub/v1/passkeys/assertion-options': { body: { options: { challenge: b64url('c'), allowCredentials: [] } } },
      'POST /hub/v1/passkeys/step-up': { body: { step_up: 'su_token', expires_at: '2026-11-26T09:05:00Z' } },
    });
    expect(passkeysSupported()).toBe(true);
    expect(await unlockWithPasskey(client())).toBe('su_token');
    expect(currentStepUp()).toBe('su_token');
    // Memory only: never in the storages a script of the origin could read later.
    expect(JSON.stringify({ ...localStorage })).not.toContain('su_');
    expect(JSON.stringify({ ...sessionStorage })).not.toContain('su_');
    vi.advanceTimersByTime(4.5 * 60_000 + 1);
    expect(currentStepUp()).toBeNull();
    webauthn.restore();
  });

  it('goes with every call while it lives, so the chat may say where the user was', async () => {
    signIn();
    const webauthn = fakeWebAuthn();
    const calls = mockFetch({
      'POST /hub/v1/passkeys/assertion-options': { body: { options: { challenge: b64url('c'), allowCredentials: [] } } },
      'POST /hub/v1/passkeys/step-up': { body: { step_up: 'su_token', expires_at: '2026-11-26T09:05:00Z' } },
      'GET /hub/v1/chat/messages': { body: { messages: [], before: null } },
    });
    await hub.request('/chat/messages', { etag: false });
    await unlockWithPasskey(hub);
    await hub.request('/chat/messages', { etag: false });
    forgetStepUp();
    await hub.request('/chat/messages', { etag: false });
    const reads = calls.filter((call) => call.path === '/hub/v1/chat/messages');
    expect(reads.map((call) => call.headers.get('X-Hub-Step-Up'))).toEqual([null, 'su_token', null]);
    webauthn.restore();
  });
});
