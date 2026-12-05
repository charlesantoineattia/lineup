import { screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { tokenStore } from '../../auth/tokenStore';
import { fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn } from '../../test/renderApp';
import { defaultMachine, detectPlatform, normalizeCode, parsePairingInput } from './pairingInput';

const WINDOWS_EDGE =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/142.0.0.0 Safari/537.36 Edg/142.0.0.0';

beforeEach(() => {
  vi.spyOn(navigator, 'userAgent', 'get').mockReturnValue(WINDOWS_EDGE);
});

afterEach(() => {
  vi.unstubAllGlobals();
});

describe('pairing input', () => {
  it('normalizes a typed code', () => {
    expect(normalizeCode(' abcd-efgh 23 ')).toBe('ABCDEFGH23');
  });

  it('reads a code, a hub://pair link or its web twin', () => {
    expect(parsePairingInput('abcde-12345')).toEqual({ code: 'ABCDE12345', host: null });
    expect(parsePairingInput('hub://pair?host=assistant-agent.cloud&code=abcde12345')).toEqual({
      code: 'ABCDE12345',
      host: 'assistant-agent.cloud',
    });
    expect(parsePairingInput('https://assistant-agent.cloud/lineup/pair?host=assistant-agent.cloud&code=ABCDE12345')).toEqual({
      code: 'ABCDE12345',
      host: 'assistant-agent.cloud',
    });
    expect(parsePairingInput('hello?')).toEqual({ error: 'invalid' });
    expect(parsePairingInput('hub://pair?host=x')).toEqual({ error: 'invalid' });
  });

  it('knows the platform and the sync name of the computer', () => {
    expect(detectPlatform({ userAgent: WINDOWS_EDGE })).toBe('windows');
    expect(detectPlatform({ userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)' })).toBe('macos');
    expect(detectPlatform({ userAgent: 'Mozilla/5.0 (X11; Linux x86_64)' })).toBe('linux');
    expect(defaultMachine('windows')).toBe('windows');
    expect(defaultMachine('macos')).toBe('mac');
    expect(defaultMachine('linux')).toBeNull();
  });
});

describe('PairingScreen', () => {
  it('sends an unpaired browser to pairing, pairs it with its default name, then opens Aujourd’hui', async () => {
    const calls = mockFetch({
      'POST /hub/v1/devices/pair': { status: 201, body: fixtures.devicePair },
      'GET /hub/v1/overview': { body: fixtures.overview, headers: { ETag: 'W/"1"' } },
    });
    renderApp('/today');

    expect(await screen.findByRole('heading', { name: 'Appairer cet appareil' })).toBeInTheDocument();
    expect(screen.getByLabelText('Nom de cet appareil')).toHaveValue('Navigateur');
    expect(screen.getByLabelText('Cet ordinateur est')).toHaveValue('windows');

    await userEvent.type(screen.getByLabelText('Code d’appairage'), 'abcde-12345');
    await userEvent.click(screen.getByRole('button', { name: 'Appairer' }));

    expect(await screen.findByRole('heading', { level: 1, name: '13 choses t’attendent.' })).toBeInTheDocument();
    const pair = calls.find((call) => call.path === '/hub/v1/devices/pair')!;
    expect(pair.method).toBe('POST');
    expect(pair.headers.has('Authorization')).toBe(false);
    expect(pair.body).toEqual({
      code: 'ABCDE12345',
      name: 'Navigateur',
      platform: 'windows',
      machine: 'windows',
      app_version: `web ${__APP_VERSION__}`,
    });
    expect(tokenStore.token()).toBe(fixtures.devicePair.token);
    const overview = calls.find((call) => call.path === '/hub/v1/overview?space=all')!;
    expect(overview.headers.get('Authorization')).toBe(`Bearer ${fixtures.devicePair.token}`);
  });

  it('says when a code expired or was already used', async () => {
    mockFetch({ 'POST /hub/v1/devices/pair': { status: 404, body: { detail: 'Unknown code.', code: 'not_found' } } });
    renderApp('/pair');
    await userEvent.type(await screen.findByLabelText('Code d’appairage'), 'ABCDE12345');
    await userEvent.click(screen.getByRole('button', { name: 'Appairer' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('Ce code a expiré ou a déjà servi. Demande-en un nouveau.');
    expect(tokenStore.token()).toBeNull();
  });

  it('fills the code in from a pairing link, and refuses one for another server', async () => {
    const calls = mockFetch({});
    renderApp('/pair?host=other.example&code=ABCDE12345');
    const field = await screen.findByLabelText('Code d’appairage');
    expect(field).toHaveValue('ABCDE12345');
    await userEvent.click(screen.getByRole('button', { name: 'Appairer' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('Ce lien vise un autre serveur (other.example).');
    expect(calls).toHaveLength(0);
  });

  it('goes back to pairing when the server answers 401, and forgets the token', async () => {
    signIn();
    mockFetch({ 'GET /hub/v1/overview': { status: 401, body: fixtures.errorUnauthorized } });
    renderApp('/today');
    expect(await screen.findByText('Cet appareil n’est plus appairé.')).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Appairer cet appareil' })).toBeInTheDocument();
    expect(tokenStore.token()).toBeNull();
  });

  it('signs out from Réglages: the server forgets the device, the browser its token', async () => {
    signIn();
    vi.spyOn(window, 'confirm').mockReturnValue(true);
    const calls = mockFetch({
      'GET /hub/v1/overview': { body: fixtures.overview },
      'DELETE /hub/v1/devices/d_162d8f3f': { status: 204 },
    });
    renderApp('/settings');
    await userEvent.click(await screen.findByRole('button', { name: 'Déconnecter' }));
    expect(await screen.findByRole('heading', { name: 'Appairer cet appareil' })).toBeInTheDocument();
    expect(screen.getByText('Déconnecté. Appaire à nouveau ce navigateur avec un nouveau code.')).toBeInTheDocument();
    await waitFor(() => expect(calls.some((call) => call.method === 'DELETE')).toBe(true));
    expect(tokenStore.token()).toBeNull();
  });
});
