import { screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { forgetStepUp } from '../../auth/passkey';
import { dataStrings, frenchLeft, inEnglish } from '../../test/english';
import { fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn } from '../../test/renderApp';
import { b64url, fakeWebAuthn, type FakeWebAuthn } from '../../test/webauthn';

let webauthn: FakeWebAuthn;

beforeEach(() => {
  inEnglish();
  webauthn = fakeWebAuthn();
});

afterEach(() => {
  webauthn.restore();
  forgetStepUp();
  vi.unstubAllGlobals();
});

const passkey = {
  id: 'pk_1',
  device: fixtures.devicePair.device.id,
  device_name: 'PC',
  rp_id: 'lineup.example.com',
  backed_up: true,
  created_at: '2026-11-26T09:00:00Z',
  last_used_at: null,
};

const status = (extra: Record<string, unknown> = {}) => ({
  client: 'web',
  trusted: true,
  available: true,
  reason: null,
  rp_id: 'lineup.example.com',
  enroll_until: null,
  passkeys: [passkey],
  step_up: false,
  ...extra,
});

describe('passkeys in English', () => {
  it('offers the passkey right after pairing', async () => {
    const enrolling = status({ enroll_until: '2026-11-26T09:10:00Z', passkeys: [] });
    mockFetch({
      'POST /hub/v1/devices/pair': { status: 201, body: fixtures.devicePair },
      'GET /hub/v1/passkeys/me': { body: enrolling },
      'GET /hub/v1/overview': { body: fixtures.overview },
    });
    renderApp('/today');
    await userEvent.type(await screen.findByLabelText('Pairing code'), 'abcde-12345');
    await userEvent.click(screen.getByRole('button', { name: 'Pair' }));
    const step = await screen.findByTestId('passkey-step');
    expect(within(step).getByRole('heading', { name: 'A passkey for your positions' })).toBeInTheDocument();
    expect(within(step).getByRole('button', { name: 'Create a passkey' })).toBeInTheDocument();
    expect(step.textContent).toContain('Without a passkey, the position history stays in the app.');
    expect(frenchLeft(step, dataStrings(fixtures.devicePair, enrolling))).toEqual([]);
  });

  it('unlocks « Mes positions » in Places', async () => {
    const day = new Date();
    day.setHours(9, 0, 0, 0);
    const at = (hours: number) => new Date(day.getTime() + hours * 3_600_000).toISOString();
    const page = {
      stays: [
        {
          start: at(3),
          end: at(4),
          latitude: 0.24,
          longitude: 0.02,
          accuracy_m: 40,
          count: 9,
          zone: null,
          address: null,
          moving: true,
          distance_m: 2400,
          path: [
            [0.23, 0.02],
            [0.25, 0.02],
          ],
        },
        { start: at(0), end: at(3), latitude: 0.23, longitude: 0.02, accuracy_m: 65, count: 212, zone: { id: 'office', name: 'Office' }, address: null },
      ],
      from: at(-72),
      to: at(6),
      next_to: null,
      retention_days: 3,
      pending: 0,
    };
    const recorded = new Date(Date.now() - 2 * 3_600_000 - 60_000).toISOString();
    const now = { location: { ...fixtures.locationNow.location, last: { ...fixtures.locationNow.location.last!, recorded_at: recorded } } };
    const routes = {
      'GET /hub/v1/overview': { body: fixtures.overview },
      'GET /hub/v1/location/zones': { body: fixtures.locationZones },
      'GET /hub/v1/location/tasks': { body: fixtures.locationTasks },
      'GET /hub/v1/location/settings': { body: fixtures.locationSettings },
      'GET /hub/v1/passkeys/me': { body: status() },
      'POST /hub/v1/passkeys/assertion-options': {
        body: { options: { challenge: b64url('c'), allowCredentials: [{ id: b64url('credential-1'), type: 'public-key' }] } },
      },
      'POST /hub/v1/passkeys/step-up': { body: { step_up: 'su_token', expires_at: '2026-11-26T09:05:00Z' } },
      'GET /hub/v1/location/history': { body: page },
      'GET /hub/v1/location': { body: now },
    };
    signIn();
    mockFetch(routes);
    renderApp('/places');
    const unlock = await screen.findByRole('button', { name: 'Unlock with a passkey' });
    const positions = screen.getByTestId('positions');
    expect(positions.textContent).toContain('They open here with this browser’s passkey');
    const data = dataStrings(fixtures.locationZones, fixtures.locationSettings, page, now);
    expect(frenchLeft(positions, data)).toEqual([]);

    await userEvent.click(unlock);
    await within(positions).findByRole('list');
    expect(positions.textContent).toMatch(/212 positions/);
    expect(positions.textContent).toMatch(/within 65\sm/);
    expect(positions.textContent).toMatch(/On the way · 2\.4\skm/);
    const last = within(positions).getByTestId('last-position');
    expect(last.textContent).toContain('Last known position');
    expect(last.textContent).toMatch(/Maison · 2\sh ago · battery 18%/);
    expect(within(positions).getByRole('button', { name: 'Lock' })).toBeInTheDocument();
    expect(frenchLeft(positions, data)).toEqual([]);
  });

  it('lists the passkeys in Settings', async () => {
    signIn();
    const listed = { passkeys: [passkey, { ...passkey, id: 'pk_2', device: 'd_00000002', device_name: 'MacBook' }] };
    mockFetch({
      'GET /hub/v1/overview': { body: fixtures.overview },
      'GET /hub/v1/passkeys': { body: listed },
    });
    renderApp('/settings');
    const section = await screen.findByTestId('passkeys');
    expect(await within(section).findByText('This browser')).toBeInTheDocument();
    expect(section.textContent).toContain('never used');
    expect(within(section).getByRole('button', { name: 'Remove the passkey of MacBook' })).toBeInTheDocument();
    expect(frenchLeft(section, dataStrings(listed))).toEqual([]);
  });
});
