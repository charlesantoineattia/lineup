import { screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { aboutStore } from '../../shared/assistant';
import { clone, fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn, type MockRoutes } from '../../test/renderApp';
import { cardLine, cardWaits } from './cardLines';

const NOW = new Date('2026-11-26T14:35:00Z');

beforeEach(() => {
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(NOW);
});

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
  aboutStore.set({ assistant_name: 'Sam', languages: ['fr', 'en'] });
});

const THREAD = { id: 'lineup', label: 'Lineup', pending: 0, voice: false };

function open(path: string, routes: MockRoutes = {}) {
  signIn();
  const calls = mockFetch({
    'GET /hub/v1/overview': { body: fixtures.overview },
    'GET /hub/v1/chat': { body: { thread: THREAD, threads: [THREAD] } },
    'GET /hub/v1/chat/messages': { body: { messages: [], before: null } },
    'GET /hub/v1/chat/proposals': { body: { proposals: [] } },
    'GET /hub/v1/portrait': { body: fixtures.portrait },
    'GET /hub/v1/dreams': { body: fixtures.dreams },
    'GET /hub/v1/followups': { body: fixtures.followUps },
    'GET /hub/v1/followups/settings': { body: fixtures.followUpsSettings },
    'GET /hub/v1/sentinel': { body: fixtures.sentinel },
    'GET /hub/v1/sentinel/devices': { body: fixtures.sentinelDevices },
    'GET /hub/v1/autonomy': { body: fixtures.autonomy },
    ...routes,
  });
  return { ...renderApp(path), calls };
}

describe('the assistant’s card', () => {
  it('opens from the chat’s title, which says when something waits', async () => {
    open('/chat');
    const title = await screen.findByRole('link', { name: 'Fiche de Sam, quelque chose t’attend' });
    expect(screen.queryByRole('button', { name: /sait et fait seul/ })).toBeNull();
    await userEvent.click(title);
    expect(await screen.findByRole('heading', { level: 1, name: 'Sam' })).toBeInTheDocument();
    expect(document.querySelector('.settings__back')).toHaveAttribute('href', '/lineup/chat');
  });

  it('names the assistant with French elision', async () => {
    aboutStore.set({ assistant_name: 'Alma', languages: ['fr'] });
    open('/chat');
    expect(await screen.findByRole('link', { name: /^Fiche d’Alma/ })).toHaveAttribute('href', '/lineup/assistant');
  });

  it('lists each screen with what is there now, and leads back to it', async () => {
    open('/assistant');
    const portrait = await screen.findByTestId('card-portrait');
    expect(portrait).toHaveTextContent('Ce qu’il sait de toi');
    expect(await within(portrait).findByText(/lignes à valider/)).toBeInTheDocument();
    expect(await within(screen.getByTestId('card-dreams')).findByText('Un rêve cette nuit')).toBeInTheDocument();
    expect(await within(screen.getByTestId('card-followUps')).findByText('1 relance à décider')).toBeInTheDocument();
    expect(await within(screen.getByTestId('card-sentinel')).findByText('1 nouvel appareil')).toBeInTheDocument();
    expect(screen.getByTestId('card-approvals')).toHaveTextContent('Ce qu’il fait seul');

    await userEvent.click(screen.getByTestId('card-followUps'));
    const back = await screen.findByRole('link', { name: 'Fiche de Sam' });
    expect(back).toHaveAttribute('href', '/lineup/assistant');
    await userEvent.click(back);
    await userEvent.click(await screen.findByTestId('card-portrait'));
    expect(await screen.findByRole('heading', { level: 1, name: 'Portrait' })).toBeInTheDocument();
    expect(document.querySelector('.settings__back')).toHaveAttribute('href', '/lineup/assistant');
  });

  it('lists only what the hub serves', async () => {
    aboutStore.set({ assistant_name: 'Sam', languages: ['fr'], features: ['chat', 'dreams'] });
    open('/assistant');
    expect(await screen.findByTestId('card-dreams')).toBeInTheDocument();
    expect(screen.queryByTestId('card-portrait')).toBeNull();
    expect(screen.queryByTestId('card-approvals')).toBeNull();
  });
});

describe('the card’s lines', () => {
  it('waits for nothing when nothing was read', () => {
    expect(cardLine('portrait', {})).toBeNull();
    expect(cardWaits({})).toBe(false);
  });

  it('counts what is kept, and says when nothing is new', () => {
    const portrait = clone(fixtures.portrait);
    portrait.portrait = null;
    expect(cardLine('portrait', { portrait })).toEqual({ text: `${portrait.memory!.facts.length} faits retenus`, waits: false });
    const dreams = clone(fixtures.dreams);
    dreams.last_night = null;
    expect(cardLine('dreams', { dreams })).toEqual({ text: 'Rien de neuf', waits: false });
    const autonomy = clone(fixtures.autonomy);
    autonomy.settings.enabled = false;
    expect(cardLine('approvals', { autonomy })).toEqual({ text: 'Coupé', waits: false });
    expect(cardWaits({ portrait, dreams, autonomy })).toBe(false);
  });
});
