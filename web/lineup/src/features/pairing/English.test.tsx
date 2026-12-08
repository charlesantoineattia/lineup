import { screen } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { dataStrings, frenchLeft, inEnglish } from '../../test/english';
import { fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn } from '../../test/renderApp';

const WINDOWS_EDGE =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/142.0.0.0 Safari/537.36 Edg/142.0.0.0';

beforeEach(() => {
  vi.spyOn(navigator, 'userAgent', 'get').mockReturnValue(WINDOWS_EDGE);
  inEnglish();
});

afterEach(() => {
  vi.unstubAllGlobals();
});

const pairing = () => document.querySelector('main.pairing')!;

describe('pairing in English', () => {
  it('shows the pairing screen', async () => {
    mockFetch({});
    renderApp('/pair');
    expect(await screen.findByRole('heading', { name: 'Pair this device' })).toBeInTheDocument();
    expect(screen.getByLabelText('Name of this device')).toHaveValue('Browser');
    expect(screen.getByLabelText('Pairing code')).toHaveAttribute('placeholder', 'The 10-character code or the hub://pair link');
    expect(screen.getByRole('button', { name: 'Pair' })).toBeInTheDocument();
    expect(frenchLeft(pairing())).toEqual([]);
  });

  it('says why a code is refused', async () => {
    const expired = { detail: 'Unknown code.', code: 'not_found' };
    mockFetch({ 'POST /hub/v1/devices/pair': { status: 404, body: expired } });
    renderApp('/pair');
    await userEvent.type(await screen.findByLabelText('Pairing code'), 'ABCDE12345');
    await userEvent.click(screen.getByRole('button', { name: 'Pair' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('This code has expired or was already used. Ask for a new one.');
    expect(frenchLeft(pairing(), dataStrings(expired))).toEqual([]);

    await userEvent.clear(screen.getByLabelText('Pairing code'));
    await userEvent.type(screen.getByLabelText('Pairing code'), 'nope?');
    await userEvent.click(screen.getByRole('button', { name: 'Pair' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('This isn’t a pairing code');
    expect(frenchLeft(pairing())).toEqual([]);
  });

  it('says when this device is no longer paired', async () => {
    signIn();
    mockFetch({ 'GET /hub/v1/overview': { status: 401, body: fixtures.errorUnauthorized } });
    renderApp('/today');
    expect(await screen.findByText('This device is no longer paired.')).toBeInTheDocument();
    expect(frenchLeft(pairing(), dataStrings(fixtures.errorUnauthorized))).toEqual([]);
  });
});
