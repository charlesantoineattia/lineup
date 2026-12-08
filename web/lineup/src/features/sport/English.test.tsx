import { render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { createMemoryRouter, RouterProvider } from 'react-router';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { AppProviders, createQueryClient } from '../../app/App';
import { BASE_PATH } from '../../app/links';
import { dataStrings, frenchLeft, inEnglish } from '../../test/english';
import { clone, fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn, type MockRoutes } from '../../test/renderApp';
import { ProgrammeView } from './ProgrammeView';

const NOW = new Date('2026-11-26T14:35:00Z');
const GUIDE = 'programme-haut-du-corps';
const LOG = 'b314700461e0';

const BODIES = [
  fixtures.overview,
  fixtures.guides,
  fixtures.logs,
  fixtures.guideWorkout,
  fixtures.log,
  fixtures.exerciseHistory,
];
const data = () => dataStrings(...BODIES);

beforeEach(() => {
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(NOW);
  inEnglish();
});

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

function routes(extra: MockRoutes = {}): MockRoutes {
  return {
    'GET /hub/v1/overview': { body: fixtures.overview },
    'GET /hub/v1/guides': { body: fixtures.guides },
    'GET /hub/v1/logs': { body: fixtures.logs },
    [`GET /hub/v1/guides/${GUIDE}`]: { body: fixtures.guideWorkout },
    [`GET /hub/v1/logs/${LOG}`]: { body: fixtures.log },
    'GET /hub/v1/exercises/history': { body: fixtures.exerciseHistory },
    ...extra,
  };
}

function open(path: string, extra: MockRoutes = {}) {
  signIn();
  mockFetch(routes(extra));
  return renderApp(path);
}

const main = () => document.querySelector('main') as HTMLElement;

describe('Sport in English', () => {
  it('lists the programmes and the history row', async () => {
    open('/sport');
    await screen.findByRole('link', { name: /Programme haut du corps/ });
    expect(main()).toHaveTextContent('Session history');
    expect(main()).toHaveTextContent('2 d ago');
    expect(frenchLeft(main(), data())).toEqual([]);
  });

  it('says there is no programme yet', async () => {
    open('/sport', { 'GET /hub/v1/guides': { body: fixtures.guidesEmpty } });
    await waitFor(() => expect(main()).toHaveTextContent('No programme yet: ask Sam for one.'));
    expect(frenchLeft(main(), dataStrings(...BODIES, fixtures.guidesEmpty))).toEqual([]);
  });

  it('opens the form of a session done afterwards', async () => {
    open('/sport');
    await screen.findByRole('link', { name: /Programme haut du corps/ });
    await userEvent.click(screen.getByRole('button', { name: 'Session done' }));
    const dialog = await screen.findByRole('dialog', { name: 'Session done' });
    await within(dialog).findByRole('radio', { name: 'Séance B' });
    expect(within(dialog).getByText('Added afterwards')).toBeInTheDocument();
    expect(frenchLeft(dialog, data())).toEqual([]);
  });

  it('shows a week of the history, and a day with no session', async () => {
    open('/sport?week=2026-11-26');
    expect(await screen.findByRole('heading', { name: 'This week' })).toBeInTheDocument();
    await screen.findByRole('region', { name: /^Tuesday,? (24 November|November 24)$/ });
    expect(screen.getByRole('region', { name: 'Previous weeks' })).toBeInTheDocument();
    expect(frenchLeft(main(), data())).toEqual([]);
  });

  it('shows an empty day', async () => {
    open('/sport?day=2026-11-25');
    expect(await screen.findByText('No session that day.')).toBeInTheDocument();
    expect(frenchLeft(main(), data())).toEqual([]);
  });

  it('edits a logged session', async () => {
    open(`/log/${LOG}`);
    const dialog = await screen.findByRole('dialog', { name: 'Edit the session' });
    await within(dialog).findByLabelText('Date');
    expect(frenchLeft(dialog, data())).toEqual([]);
  });

  it('shows a programme and an exercise sheet', async () => {
    signIn();
    mockFetch(routes());
    const guide = clone(fixtures.guideWorkout);
    const router = createMemoryRouter(
      [{ path: '/guide/:id', element: <ProgrammeView guide={guide.guide} logs={guide.logs} /> }],
      { basename: BASE_PATH, initialEntries: [`${BASE_PATH}/guide/${GUIDE}`] },
    );
    const queryClient = createQueryClient();
    queryClient.setDefaultOptions({ queries: { retry: false } });
    const { container } = render(
      <AppProviders queryClient={queryClient}>
        <RouterProvider router={router} />
      </AppProviders>,
    );
    const card = screen.getByRole('article', { name: 'Séance A' });
    expect(card).toHaveTextContent('6 exercises');
    expect(card).toHaveTextContent('12 reps');
    expect(frenchLeft(container, data())).toEqual([]);
    await userEvent.click(within(card).getByRole('button', { name: /Pompes/ }));
    const sheet = await screen.findByRole('dialog', { name: 'Pompes' });
    await within(sheet).findByText(/^Tue,? (24 Nov|Nov 24)$/);
    expect(sheet).toHaveTextContent('In this session: Circuit principal');
    expect(frenchLeft(sheet, data())).toEqual([]);
  });

  it('runs a session and ends on the summary', async () => {
    open(`/workout/${GUIDE}/1`);
    expect(await screen.findByRole('timer', { name: 'Ready?' })).toBeInTheDocument();
    expect(frenchLeft(main(), data())).toEqual([]);
    await userEvent.keyboard('{ArrowRight}');
    expect(screen.getByRole('timer', { name: 'Work' })).toHaveTextContent('8reps');
    expect(frenchLeft(main(), data())).toEqual([]);
    await userEvent.keyboard('{Enter}');
    expect(screen.getByRole('timer', { name: 'Rest' })).toBeInTheDocument();
    expect(frenchLeft(main(), data())).toEqual([]);
    await userEvent.click(screen.getByRole('button', { name: 'End' }));
    const confirm = screen.getByRole('alertdialog');
    expect(frenchLeft(confirm, data())).toEqual([]);
    await userEvent.click(within(confirm).getByRole('button', { name: 'Finish' }));
    expect(await screen.findByRole('heading', { name: 'Summary' })).toBeInTheDocument();
    expect(screen.getByText('Session stopped')).toBeInTheDocument();
    expect(frenchLeft(main(), data())).toEqual([]);
  });
});
