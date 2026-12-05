import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import dev from '../../test/responses/dev.json';
import guides from '../../test/responses/guides.json';
import handoffs from '../../test/responses/handoffs.json';
import kbGraph from '../../test/responses/kb-graph.json';
import meals from '../../test/responses/meals.json';
import reminders from '../../test/responses/reminders.json';
import tasks from '../../test/responses/tasks.json';
import { fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn, type MockRoutes } from '../../test/renderApp';
import { SESSION_ID, sessionFixtures } from '../sessions/testFixtures';
import type { Corpus } from './corpus';
import { buildItems, normalize, parsePaletteQuery, quality, score, sections, tokens } from './engine';

const NOW = new Date('2026-11-26T14:35:00Z');

const corpus: Corpus = {
  prs: dev.prs as unknown as Corpus['prs'],
  reviews: dev.reviews as unknown as Corpus['reviews'],
  builds: dev.builds as unknown as Corpus['builds'],
  issues: dev.issues as unknown as Corpus['issues'],
  reminders: reminders.reminders as unknown as Corpus['reminders'],
  handoffs: handoffs.handoffs as unknown as Corpus['handoffs'],
  tasks: tasks.tasks as unknown as Corpus['tasks'],
  guides: guides.guides as unknown as Corpus['guides'],
  notes: kbGraph.graph.nodes as unknown as Corpus['notes'],
  meals: meals.meals as unknown as Corpus['meals'],
  sessions: sessionFixtures.sessions.sessions,
};

describe('Search engine', () => {
  it('matches ignoring case, accents and apostrophes, word starts first', () => {
    expect(normalize('Tâches d’Assistant')).toBe("taches d'assistant");
    expect(tokens('  Écris  le ')).toEqual(['ecris', 'le']);
    expect(quality('pag', 'paginate the order history')).toBe(70);
    expect(quality('order', 'paginate the order history')).toBe(60);
    expect(quality('inate', 'paginate')).toBe(30);
    expect(quality('pgnt', 'paginate')).toBeGreaterThan(0);
    expect(score(['zzz'], [{ text: 'paginate', weight: 3 }])).toBeNull();
  });

  it('reads the prefixes: > for verbs, #412 for a number, @repo for a repo', () => {
    expect(parsePaletteQuery('> actu')).toEqual({ mode: 'actions', text: 'actu' });
    expect(parsePaletteQuery('#412')).toEqual({ mode: 'number', number: '412', text: '' });
    expect(parsePaletteQuery('@shop-api csv')).toEqual({ mode: 'everything', repo: 'shop-api', text: 'csv' });
  });

  it('groups results by kind in the design’s order', () => {
    const items = buildItems(corpus, NOW);
    const found = sections('import', { items, inbox: [], recents: [], scope: 'all' });
    const groups = found.filter((s) => s.kind === 'group').map((s) => s.group);
    expect(groups).toEqual(['handoffs', 'pullRequests', 'pipelines', 'sessions']);
    expect(found[found.length - 1]!.kind).toBe('fallback');
  });

  it('finds a PR by its number and keeps a repo with @', () => {
    const items = buildItems(corpus, NOW);
    const byNumber = sections('#412', { items, inbox: [], recents: [], scope: 'all' });
    expect(byNumber[0]!.entries[0]!.title).toBe('fix(importer): read the statement dates in Europe/Paris');
    const byRepo = sections('@shop-api', { items, inbox: [], recents: [], scope: 'all' });
    expect(byRepo.flatMap((s) => s.entries).every((e) => e.item?.repo === 'shop-api')).toBe(true);
  });

  it('keeps to the scope', () => {
    const items = buildItems(corpus, NOW);
    const perso = sections('poulet', { items, inbox: [], recents: [], scope: 'pro' });
    expect(perso.filter((s) => s.kind === 'group' && s.group !== 'actions')).toEqual([]);
    const all = sections('poulet', { items, inbox: [], recents: [], scope: 'all' });
    expect(all.some((s) => s.group === 'recipes')).toBe(true);
  });
});

function routes(extra: MockRoutes = {}): MockRoutes {
  return {
    'GET /hub/v1/overview': { body: fixtures.overview },
    'GET /hub/v1/dev': { body: dev },
    'GET /hub/v1/reminders': { body: reminders },
    'GET /hub/v1/handoffs': { body: handoffs },
    'GET /hub/v1/tasks': { body: tasks },
    'GET /hub/v1/guides': { body: guides },
    'GET /hub/v1/kb/graph': { body: kbGraph },
    'GET /hub/v1/meals': { body: meals },
    'GET /hub/v1/sessions': { body: sessionFixtures.sessions },
    'GET /hub/v1/sessions/facets': { body: sessionFixtures.facets },
    'GET /hub/v1/sessions/search': { body: sessionFixtures.search },
    [`GET /hub/v1/sessions/${SESSION_ID}`]: { body: sessionFixtures.session },
    [`GET /hub/v1/sessions/${SESSION_ID}/messages`]: (_init, url) => ({
      body: url.searchParams.get('stream') ? sessionFixtures.agentMessages : sessionFixtures.messages,
    }),
    ...extra,
  };
}

beforeEach(() => {
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(NOW);
});

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

describe('Recherche', () => {
  it('shows the suggestions and the actions with nothing typed', async () => {
    signIn();
    mockFetch(routes());
    renderApp('/search');
    const list = await screen.findByRole('listbox', { name: 'Résultats' });
    expect(await within(list).findByText('Suggestions')).toBeInTheDocument();
    expect(within(list).getByText('Chercher dans les sessions…')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'PR' })).toBeInTheDocument();
  });

  it('groups what it finds, with the sessions from the server and their snippets', async () => {
    signIn();
    const calls = mockFetch(routes());
    renderApp('/search?q=import');
    const list = await screen.findByRole('listbox', { name: 'Résultats' });
    expect(await within(list).findByText('Handoffs')).toBeInTheDocument();
    expect(within(list).getByText('Pull requests')).toBeInTheDocument();
    expect(within(list).getByText('Pipelines')).toBeInTheDocument();
    await within(list).findByText('importers');
    expect(within(list).getByText('importers').tagName).toBe('MARK');
    const search = calls.find((call) => call.path.startsWith('/hub/v1/sessions/search'))!;
    expect(search.path).toContain('q=import');
  });

  it('moves through the results with the keyboard and opens one', async () => {
    signIn();
    mockFetch(routes());
    const { router } = renderApp('/search?q=importer');
    const field = await screen.findByRole('searchbox', { name: 'PR, rappels, recettes, sessions…' });
    const list = await screen.findByRole('listbox', { name: 'Résultats' });
    await within(list).findByText('importers');
    const options = within(list).getAllByRole('option');
    expect(options[0]).toHaveAttribute('aria-selected', 'true');
    field.focus();
    await userEvent.keyboard('{ArrowDown}');
    expect(within(list).getAllByRole('option')[1]).toHaveAttribute('aria-selected', 'true');
    const session = within(list).getAllByRole('option').findIndex((option) => option.textContent?.includes('importers'));
    for (let i = 1; i < session; i += 1) await userEvent.keyboard('{ArrowDown}');
    await userEvent.keyboard('{Enter}');
    await waitFor(() => expect(router.state.location.pathname).toBe(`/lineup/session/${SESSION_ID}`));
    expect(router.state.location.search).toBe('?m=0&agent=agent-a7c1');
  });

  it('keeps to a quick filter, and says when it finds nothing', async () => {
    signIn();
    mockFetch(routes({ 'GET /hub/v1/sessions/search': { body: sessionFixtures.searchEmpty } }));
    renderApp('/search?q=zzzz');
    expect(await screen.findByText(/^Rien pour «\sZZZZ\s»\.$/i)).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Chercher aussi dans les automatisations' })).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: 'PR' }));
    expect(await screen.findByText(/^Rien pour «\szzzz\s» dans PR\.$/)).toBeInTheDocument();
  });
});

describe('Palette', () => {
  it('searches everything and opens a result with Entrée', async () => {
    signIn();
    mockFetch(routes());
    const { router } = renderApp('/today');
    await screen.findByRole('heading', { level: 1, name: '13 choses t’attendent.' });
    await userEvent.keyboard('{Control>}k{/Control}');
    const palette = screen.getByRole('dialog', { name: 'Palette de commandes' });
    await userEvent.type(within(palette).getByRole('textbox'), '#412');
    const option = await within(palette).findByRole('option', { name: /read the statement dates/ });
    expect(option).toHaveAttribute('aria-selected', 'true');
    await userEvent.keyboard('{Enter}');
    await waitFor(() => expect(router.state.location.pathname).toBe('/lineup/pr/widgets-412-117f2240'));
  });

  it('lists an item’s actions with Ctrl+Entrée, the resume command for a session', async () => {
    const user = userEvent.setup();
    signIn();
    mockFetch(routes());
    renderApp('/today');
    await screen.findByRole('heading', { level: 1, name: '13 choses t’attendent.' });
    await user.keyboard('{Control>}k{/Control}');
    const palette = screen.getByRole('dialog', { name: 'Palette de commandes' });
    await user.type(within(palette).getByRole('textbox'), 'importer dates');
    // The server's group: the session found in full text.
    await within(palette).findByText('importers');
    const options = within(palette).getAllByRole('option');
    const index = options.findIndex((option) => option.textContent?.includes('importers'));
    for (let i = 0; i < index; i += 1) await user.keyboard('{ArrowDown}');
    await user.keyboard('{Control>}{Enter}{/Control}');
    await user.click(within(palette).getByRole('option', { name: /Copier la commande de reprise/ }));
    expect(await navigator.clipboard.readText()).toBe(`claude --resume ${SESSION_ID}`);
  });

  it('goes to a place by name', async () => {
    signIn();
    mockFetch(routes());
    const { router } = renderApp('/today');
    await screen.findByRole('heading', { level: 1, name: '13 choses t’attendent.' });
    await userEvent.keyboard('{Control>}k{/Control}');
    await userEvent.type(within(screen.getByRole('dialog')).getByRole('textbox'), 'sessions');
    await userEvent.click(await screen.findByRole('option', { name: 'Aller à Sessions' }));
    await waitFor(() => expect(router.state.location.pathname).toBe('/lineup/session'));
  });
});
