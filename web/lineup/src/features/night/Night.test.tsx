import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { aboutStore } from '../../shared/assistant';
import { clone, fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn, type MockRoutes } from '../../test/renderApp';

const NOW = new Date('2026-11-26T14:35:00Z'); // 15:35 in Paris, the fixtures' day

beforeEach(() => {
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(NOW);
});

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
  aboutStore.set({ assistant_name: 'Sam', languages: ['fr', 'en'] });
});

function open(path: string, routes: MockRoutes = {}) {
  signIn();
  const calls = mockFetch({
    'GET /hub/v1/overview': { body: fixtures.overview },
    'GET /hub/v1/portrait': { body: fixtures.portrait },
    'GET /hub/v1/dreams': { body: fixtures.dreams },
    'GET /hub/v1/autonomy': { body: fixtures.autonomy },
    'GET /hub/v1/reminders': { body: fixtures.reminders },
    ...routes,
  });
  return { ...renderApp(path), calls };
}

const writes = (calls: ReturnType<typeof mockFetch>) =>
  calls.filter((call) => call.method !== 'GET').map((call) => [call.method, call.path, call.body]);
const toastText = () => document.querySelector('.toast-region')?.textContent ?? '';
const row = (id: string) => document.querySelector(`[data-testid="${id}"]`) as HTMLElement;
const section = (name: string | RegExp) => screen.getByRole('region', { name }) as HTMLElement;

describe('Portrait', () => {
  it('reads it whole: the waiting portrait, the adopted one, the memory, the guesses, the approvals', async () => {
    open('/portrait');
    expect(await screen.findByRole('heading', { level: 1, name: 'Portrait' })).toBeInTheDocument();
    await screen.findByText('Proposé cette nuit');
    const waiting = section('Proposé cette nuit');
    expect(waiting.textContent).toContain('Tu cuisines plus le soir');
    expect(waiting.textContent).toContain('Ce qui compte pour toi en ce moment');
    expect(waiting.textContent).toContain('Écrit la nuit du mer. 25 nov.');
    expect(section('Ton portrait').textContent).toContain('Adopté le jeu. 19 nov.');
    expect(row('line-f_5e0b2d7c9a1f').textContent).toContain('Retenu le ven. 20 nov. · jusqu’au lun. 30 nov.');
    expect(section(/À retenir/).textContent).toContain('Fait les courses le samedi matin');
    const guesses = section('Tes journées devinées');
    expect(guesses.textContent).toContain('13 sur 20 devinettes justes en 14 jours');
    expect(guesses.textContent).toContain('80');
    expect(within(guesses).getAllByText('Juste')).toHaveLength(2);
    expect(within(guesses).getByText('Ratée')).toBeInTheDocument();
    await waitFor(() => expect(screen.getByRole('region', { name: 'Ce que je fais sans demander' })).toBeInTheDocument());
  });

  it('adopts the waiting portrait with a line dropped and one reworded', async () => {
    const { calls } = open('/portrait', {
      'POST /hub/v1/portrait/adopt': { body: { ...clone(fixtures.portrait), portrait: { ...fixtures.portrait.portrait!, waiting: null } } },
    });
    await screen.findByText('Proposé cette nuit');
    await userEvent.click(within(row('line-p_b2c3d4e5f6a1')).getByRole('button', { name: 'Écarter' }));
    expect(row('line-p_b2c3d4e5f6a1')).toHaveClass('night__line--dropped');
    await userEvent.click(within(row('line-p_c3d4e5f6a1b2')).getByRole('button', { name: 'Reformuler' }));
    const dialog = screen.getByRole('dialog', { name: 'Reformuler' });
    const box = within(dialog).getByRole('textbox');
    await userEvent.clear(box);
    await userEvent.type(box, 'Courir deux fois par semaine');
    await userEvent.click(within(dialog).getByRole('button', { name: 'Enregistrer' }));
    await userEvent.click(screen.getByRole('button', { name: 'Adopter 4 lignes sur 5' }));
    await waitFor(() => expect(toastText()).toContain('Portrait adopté'));
    expect(writes(calls)).toEqual([
      [
        'POST',
        '/hub/v1/portrait/adopt',
        { rev: '1b9e0c4d2a8f7e63', drop: ['p_b2c3d4e5f6a1'], edits: { p_c3d4e5f6a1b2: 'Courir deux fois par semaine' } },
      ],
    ]);
    expect(screen.queryByText('Proposé cette nuit')).toBeNull();
  });

  it('reads again when the portrait changed elsewhere', async () => {
    const { calls } = open('/portrait', {
      'POST /hub/v1/portrait/adopt': { status: 412, body: { ...fixtures.errorChangedElsewhere, current: {} } },
    });
    await screen.findByText('Proposé cette nuit');
    await userEvent.click(screen.getByRole('button', { name: 'Adopter' }));
    await waitFor(() => expect(toastText()).toContain('Ça a changé entre-temps'));
    await waitFor(() => expect(calls.filter((call) => call.path === '/hub/v1/portrait')).toHaveLength(2));
  });

  it('refuses the waiting portrait after asking', async () => {
    const { calls } = open('/portrait', { 'POST /hub/v1/portrait/drop': { body: fixtures.portrait } });
    await screen.findByText('Proposé cette nuit');
    await userEvent.click(screen.getByRole('button', { name: 'Refuser' }));
    await userEvent.click(within(screen.getByRole('alertdialog')).getByRole('button', { name: 'Refuser' }));
    await waitFor(() => expect(writes(calls)).toEqual([['POST', '/hub/v1/portrait/drop', { rev: '1b9e0c4d2a8f7e63' }]]));
  });

  it('rewords and forgets a fact of the memory, and a line of the adopted portrait', async () => {
    const { calls } = open('/portrait', {
      'PATCH /hub/v1/portrait/facts/f_2b1c0e9d4a7f': { body: fixtures.portrait },
      'DELETE /hub/v1/portrait/facts/f_8d3a6c1e0b9f': { body: fixtures.portrait },
      'DELETE /hub/v1/portrait/items/p_2c9e4a1b7d0f': { body: fixtures.portrait },
    });
    await screen.findByText('A un chat nommé Miso');
    await userEvent.click(within(row('line-f_2b1c0e9d4a7f')).getByRole('button', { name: 'Reformuler' }));
    const box = within(screen.getByRole('dialog')).getByRole('textbox');
    await userEvent.clear(box);
    await userEvent.type(box, 'A deux chats');
    await userEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Enregistrer' }));
    await waitFor(() => expect(toastText()).toContain('Fait reformulé'));

    await userEvent.click(within(row('line-f_8d3a6c1e0b9f')).getByRole('button', { name: 'Oublier' }));
    await userEvent.click(within(screen.getByRole('alertdialog', { name: /Oublier ce fait/ })).getByRole('button', { name: 'Oublier' }));
    await userEvent.click(within(row('line-p_2c9e4a1b7d0f')).getByRole('button', { name: 'Oublier' }));
    await userEvent.click(within(screen.getByRole('alertdialog')).getByRole('button', { name: 'Oublier' }));
    await waitFor(() =>
      expect(writes(calls)).toEqual([
        ['PATCH', '/hub/v1/portrait/facts/f_2b1c0e9d4a7f', { text: 'A deux chats' }],
        ['DELETE', '/hub/v1/portrait/facts/f_8d3a6c1e0b9f', undefined],
        ['DELETE', '/hub/v1/portrait/items/p_2c9e4a1b7d0f', undefined],
      ]),
    );
  });

  it('keeps a fact the night proposed only on the user’s tap', async () => {
    const { calls } = open('/portrait', {
      'POST /hub/v1/dreams/2026-11-25/facts/k_7d0a3c9b1e2f': { body: { night: fixtures.dreams.nights[0] } },
    });
    await screen.findByText('Fait les courses le samedi matin');
    await userEvent.click(within(row('keep-k_7d0a3c9b1e2f')).getByRole('button', { name: 'Retenir' }));
    await waitFor(() =>
      expect(writes(calls)).toEqual([['POST', '/hub/v1/dreams/2026-11-25/facts/k_7d0a3c9b1e2f', { answer: 'kept' }]]),
    );
  });

  it('says when the memory cannot be read, and hides what the hub does not serve', async () => {
    const answer = clone(fixtures.portrait);
    answer.memory = { facts: [], unavailable: true };
    answer.guesses = null;
    answer.portrait = null;
    answer.to_keep = [];
    open('/portrait', { 'GET /hub/v1/portrait': { body: answer } });
    expect(await screen.findByText('La mémoire n’a pas pu être lue. Réessaie dans un moment.')).toBeInTheDocument();
    expect(screen.queryByText('Tes journées devinées')).toBeNull();
    expect(screen.queryByText('Ton portrait')).toBeNull();
  });
});

describe('Rêves', () => {
  it('shows last night, its proposal apart, and the nights before', async () => {
    open('/dreams');
    expect(await screen.findByRole('heading', { level: 1, name: 'Rêves' })).toBeInTheDocument();
    const last = await screen.findByRole('article', { name: 'Nuit du mer. 25 nov.' });
    expect(last.textContent).toContain('recettes au potiron');
    expect(last.textContent).toContain('Raconté à 08:02');
    expect(within(last).getByText('Te proposer une soupe de saison chaque dimanche ?')).toBeInTheDocument();
    expect(within(row('fact-k_1a9c3e5b7d0f')).getByText('Retenu')).toBeInTheDocument();
    expect(last.textContent).toContain('Une idée pour toi');
    const before = section('Les nuits d’avant');
    expect(within(before).getByRole('article', { name: 'Nuit du lun. 23 nov.' })).toBeInTheDocument();
    const ideaOnly = within(before).getByRole('article', { name: 'Nuit du sam. 21 nov.' });
    expect(ideaOnly.textContent).toContain('Pas reprise');
    expect(within(ideaOnly).getByRole('button', { name: 'Écarté' })).toHaveAttribute('aria-pressed', 'true');
  });

  it('keeps a dream, drops a fact and keeps an idea', async () => {
    const night = clone(fixtures.dreams.nights[0]!);
    const { calls } = open('/dreams', {
      'POST /hub/v1/dreams/2026-11-25/answer': { body: { night: { ...night, answer: 'kept' } } },
      'POST /hub/v1/dreams/2026-11-25/facts/k_7d0a3c9b1e2f': {
        body: { night: { ...night, answer: 'kept', facts: [{ ...night.facts[0]!, answer: 'dropped' }, night.facts[1]!] } },
      },
      'POST /hub/v1/dreams/2026-11-25/idea': { body: { night: { ...night, idea: { ...night.idea!, answer: 'kept' } } } },
    });
    const last = await screen.findByRole('article', { name: 'Nuit du mer. 25 nov.' });
    await userEvent.click(within(within(last).getByRole('group', { name: 'Nuit du mer. 25 nov.' })).getByRole('button', { name: 'Garder' }));
    await waitFor(() => expect(toastText()).toContain('Rêve gardé'));
    await userEvent.click(within(row('fact-k_7d0a3c9b1e2f')).getByRole('button', { name: 'Écarter' }));
    await waitFor(() => expect(within(row('fact-k_7d0a3c9b1e2f')).getByText('Écarté')).toBeInTheDocument());
    await userEvent.click(within(within(last).getByRole('group', { name: 'Une idée pour toi' })).getByRole('button', { name: 'Garder' }));
    await waitFor(() => expect(toastText()).toContain('Idée gardée'));
    expect(writes(calls)).toEqual([
      ['POST', '/hub/v1/dreams/2026-11-25/answer', { answer: 'kept' }],
      ['POST', '/hub/v1/dreams/2026-11-25/facts/k_7d0a3c9b1e2f', { answer: 'dropped' }],
      ['POST', '/hub/v1/dreams/2026-11-25/idea', { answer: 'kept' }],
    ]);
  });

  it('turns a proposal into a reminder with the reminder form, prefilled', async () => {
    open('/dreams');
    const last = await screen.findByRole('article', { name: 'Nuit du mer. 25 nov.' });
    await userEvent.click(within(last).getAllByRole('button', { name: 'En faire un rappel' })[0]!);
    const dialog = await screen.findByRole('dialog');
    expect(within(dialog).getByDisplayValue('Te proposer une soupe de saison chaque dimanche ?')).toBeInTheDocument();
  });

  it('offers no reminder while the hub serves none', async () => {
    aboutStore.set({ assistant_name: 'Sam', languages: ['fr'], features: ['dreams', 'portrait'] });
    open('/dreams');
    await screen.findByRole('article', { name: 'Nuit du mer. 25 nov.' });
    expect(screen.queryByRole('button', { name: 'En faire un rappel' })).toBeNull();
  });

  it('says when no night left anything', async () => {
    open('/dreams', { 'GET /hub/v1/dreams': { body: { today: '2026-11-26', last_night: null, nights: [], ideas: false } } });
    expect(await screen.findByText(/Aucun rêve encore/)).toBeInTheDocument();
  });
});

describe('the sidebar', () => {
  it('leads to Portrait and Rêves when the hub serves them, and hides them otherwise', async () => {
    open('/today');
    const nav = await screen.findByRole('complementary', { name: 'Barre latérale' });
    expect(within(nav).getByRole('link', { name: 'Portrait' })).toHaveAttribute('href', '/lineup/portrait');
    expect(within(nav).getByRole('link', { name: 'Rêves' })).toHaveAttribute('href', '/lineup/dreams');
  });

  it('hides them when /about leaves them out', async () => {
    aboutStore.set({ assistant_name: 'Sam', languages: ['fr'], features: ['reminders'] });
    open('/today');
    const nav = await screen.findByRole('complementary', { name: 'Barre latérale' });
    expect(within(nav).queryByRole('link', { name: 'Portrait' })).toBeNull();
    expect(within(nav).queryByRole('link', { name: 'Rêves' })).toBeNull();
  });
});
