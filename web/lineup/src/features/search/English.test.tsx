import { screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { dataStrings, frenchLeft, inEnglish } from '../../test/english';
import { fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn, type MockRoutes } from '../../test/renderApp';
import dev from '../../test/responses/dev.json';
import guides from '../../test/responses/guides.json';
import handoffs from '../../test/responses/handoffs.json';
import kbGraph from '../../test/responses/kb-graph.json';
import meals from '../../test/responses/meals.json';
import reminders from '../../test/responses/reminders.json';
import tasks from '../../test/responses/tasks.json';
import { sessionFixtures } from '../sessions/testFixtures';

const NOW = new Date('2026-11-26T14:35:00Z');

const data = dataStrings(dev, guides, handoffs, kbGraph, meals, reminders, tasks, sessionFixtures, fixtures.overview);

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
    ...extra,
  };
}

beforeEach(() => {
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(NOW);
  inEnglish();
});

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

const main = () => document.querySelector('main')!;

describe('Search in English', () => {
  it('shows the suggestions and the actions with nothing typed', async () => {
    signIn();
    mockFetch(routes());
    renderApp('/search');
    const list = await screen.findByRole('listbox', { name: 'Results' });
    expect(await within(list).findByText('Suggestions')).toBeInTheDocument();
    expect(within(list).getByText('Search the sessions…')).toBeInTheDocument();
    expect(screen.getByRole('searchbox', { name: 'PRs, reminders, recipes, sessions…' })).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
  });

  it('groups what it finds, with the sessions from the server', async () => {
    signIn();
    mockFetch(routes());
    renderApp('/search?q=import');
    const list = await screen.findByRole('listbox', { name: 'Results' });
    expect(await within(list).findByText('Handoffs')).toBeInTheDocument();
    await within(list).findByText('importers');
    expect(frenchLeft(main(), data)).toEqual([]);
  });

  it('lists every kind with its context in English', async () => {
    signIn();
    mockFetch(routes());
    renderApp('/search?q=a');
    const list = await screen.findByRole('listbox', { name: 'Results' });
    expect(await within(list).findByText('Reminders')).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
  });

  it('says when it finds nothing, and in a quick filter', async () => {
    signIn();
    mockFetch(routes({ 'GET /hub/v1/sessions/search': { body: sessionFixtures.searchEmpty } }));
    renderApp('/search?q=zzzz');
    expect(await screen.findByText('Nothing for “zzzz”.')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Search the automations too' })).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
    await userEvent.click(screen.getByRole('button', { name: 'PR' }));
    expect(await screen.findByText('Nothing for “zzzz” in PR.')).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
  });

  it('shows a quick filter’s items with nothing typed', async () => {
    signIn();
    mockFetch(routes());
    renderApp('/search');
    await screen.findByRole('listbox', { name: 'Results' });
    await userEvent.click(screen.getByRole('button', { name: 'Reminders' }));
    expect(frenchLeft(main(), data)).toEqual([]);
  });

  it('runs the palette in English, with an item’s actions', async () => {
    const user = userEvent.setup();
    signIn();
    mockFetch(routes());
    renderApp('/search');
    await screen.findByRole('listbox', { name: 'Results' });
    await user.keyboard('{Control>}k{/Control}');
    const palette = screen.getByRole('dialog', { name: 'Command palette' });
    await user.type(within(palette).getByRole('textbox'), 'importer dates');
    await within(palette).findByText('importers');
    expect(frenchLeft(palette, data)).toEqual([]);
    const options = within(palette).getAllByRole('option');
    const index = options.findIndex((option) => option.textContent?.includes('importers'));
    for (let i = 0; i < index; i += 1) await user.keyboard('{ArrowDown}');
    await user.keyboard('{Control>}{Enter}{/Control}');
    expect(within(palette).getByRole('option', { name: /Copy the resume command/ })).toBeInTheDocument();
    expect(frenchLeft(palette, data)).toEqual([]);
  });

  it('lists the palette’s verbs in English', async () => {
    const user = userEvent.setup();
    signIn();
    mockFetch(routes());
    renderApp('/search');
    await screen.findByRole('listbox', { name: 'Results' });
    await user.keyboard('{Control>}k{/Control}');
    const palette = screen.getByRole('dialog', { name: 'Command palette' });
    await user.type(within(palette).getByRole('textbox'), '>');
    expect(await within(palette).findByRole('option', { name: 'Go to Sessions' })).toBeInTheDocument();
    expect(within(palette).getByRole('option', { name: 'Refresh' })).toBeInTheDocument();
    expect(frenchLeft(palette, data)).toEqual([]);
  });
});
