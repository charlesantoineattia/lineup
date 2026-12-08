import { act, fireEvent, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { newsReadBatches } from '../../api/dev';
import type { AttentionItem, Overview } from '../../api/overview';
import { undoWindow } from '../../shared/staging';
import { dataStrings, frenchLeft, inEnglish } from '../../test/english';
import { clone, fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn, type MockRoutes } from '../../test/renderApp';

const NOW = new Date('2026-11-26T14:35:00Z'); // 15:35 in Paris, the fixtures' day
const MERGED = 'fix(onboarding): typo on the welcome screen';
const CRASH = 'Crash on start when the statements folder is empty';
const CSV = 'Document the CSV columns of the export';
const HANDOFF = "Rédiger la doc d'exploitation";

/** A run that succeeded a few minutes ago, as the overview lists it in « Nouveautés ». */
const RUN: AttentionItem = {
  kind: 'build',
  id: 'b_5d1c2a90',
  space: 'pro',
  title: 'Tests',
  ref: 'acme/widgets · main',
  reason: 'run_done',
  severity: 0,
  tone: 'ok',
  host: 'github',
  at: '2026-11-26T14:20:00Z',
  unread: false,
};

beforeEach(() => {
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(NOW);
  undoWindow.ms = 30;
});

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
  undoWindow.ms = 5000;
});

/** The overview as the hub serves it, and what a read removes from it. */
function hub(routes: MockRoutes = {}, news?: (served: Overview) => AttentionItem[]) {
  const served = clone(fixtures.overview);
  served.news = news ? news(served) : [RUN, ...served.news];
  const read = (kind: string, id: string) => {
    served.news = served.news.filter((item) => !(item.kind === kind && item.id === id));
  };
  signIn();
  const calls = mockFetch({
    'GET /hub/v1/overview': () => ({ body: served }),
    'POST /hub/v1/dev/news/read': (init) => {
      const body = JSON.parse(String(init.body)) as { prs?: string[]; issues?: string[]; builds?: string[] };
      for (const id of body.prs ?? []) read('pr', id);
      for (const id of body.issues ?? []) read('issue', id);
      for (const id of body.builds ?? []) read('build', id);
      return { body: { prs: [], issues: [], builds: [] } };
    },
    'POST /hub/v1/dev/prs/widgets-432-1c885bfd/read': () => {
      read('pr', 'widgets-432-1c885bfd');
      return { body: { pr: {} } };
    },
    'POST /hub/v1/dev/issues/acme-widgets-9/read': () => {
      read('issue', 'acme-widgets-9');
      return { body: { issue: {} } };
    },
    [`PUT /hub/v1/dev/builds/${RUN.id}/ack`]: () => {
      read('build', RUN.id);
      return { body: { build: {} } };
    },
    ...routes,
  });
  renderApp('/today');
  return calls;
}

const news = () => screen.getByRole('region', { name: 'Nouveautés' });
const titles = () => [...news().querySelectorAll('.row__title')].map((node) => node.textContent);
const rowOf = (title: string) =>
  [...news().querySelectorAll('.row')].find((node) => node.querySelector('.row__title')?.textContent === title) as HTMLElement;
const toastText = () => document.querySelector('.toast-region')?.textContent ?? '';
const writes = (calls: ReturnType<typeof mockFetch>) =>
  calls.filter((call) => call.method !== 'GET').map((call) => `${call.method} ${call.path.replace('/hub/v1', '')}`);

describe('Nouveautés: marquer comme lu', () => {
  it('offers « Marquer comme lu » on each PR, issue and run row, and « Tout marquer lu » on the header', async () => {
    hub();
    await screen.findByRole('region', { name: 'Nouveautés' });
    expect(titles()).toEqual(['Tests', MERGED, CRASH, HANDOFF, CSV]);
    for (const title of ['Tests', MERGED, CRASH, CSV]) {
      expect(within(rowOf(title)).getByRole('button', { name: 'Marquer comme lu' })).toBeVisible();
    }
    // A handoff's run keeps « Terminer » in its own screen.
    expect(within(rowOf(HANDOFF)).queryByRole('button', { name: 'Marquer comme lu' })).toBeNull();
    expect(within(news()).getByRole('button', { name: 'Tout marquer lu' })).toBeInTheDocument();
  });

  it('reads one merged PR behind its undo toast', async () => {
    const calls = hub();
    await screen.findByRole('region', { name: 'Nouveautés' });
    await userEvent.click(within(rowOf(MERGED)).getByRole('button', { name: 'Marquer comme lu' }));
    expect(titles()).not.toContain(MERGED);
    expect(toastText()).toContain('Marqué comme lu');
    await waitFor(() => expect(writes(calls)).toEqual(['POST /dev/prs/widgets-432-1c885bfd/read']));
    // The overview read after the write no longer lists it: it stays away.
    await waitFor(() => expect(calls.filter((call) => call.method === 'GET' && call.path.startsWith('/hub/v1/overview')).length).toBeGreaterThan(1));
    expect(titles()).not.toContain(MERGED);
  });

  it('reads an issue with its read route and a run with its ack', async () => {
    const calls = hub();
    await screen.findByRole('region', { name: 'Nouveautés' });
    await userEvent.click(within(rowOf(CRASH)).getByRole('button', { name: 'Marquer comme lu' }));
    await waitFor(() => expect(writes(calls)).toEqual(['POST /dev/issues/acme-widgets-9/read']));
    await userEvent.click(within(rowOf('Tests')).getByRole('button', { name: 'Marquer comme lu' }));
    await waitFor(() => expect(writes(calls)).toContain(`PUT /dev/builds/${RUN.id}/ack`));
    expect(calls.find((call) => call.method === 'PUT')?.body).toEqual({});
  });

  it('« Tout marquer lu » takes the rows away at once, then reads exactly them in one write', async () => {
    undoWindow.ms = 5000;
    const calls = hub();
    await screen.findByRole('region', { name: 'Nouveautés' });
    // The undo window runs on the test's clock, so nothing can be sent before the checks below.
    vi.useFakeTimers({ toFake: ['Date', 'setTimeout', 'clearTimeout'], now: NOW });
    fireEvent.click(within(news()).getByRole('button', { name: 'Tout marquer lu' }));
    expect(titles()).toEqual([HANDOFF]);
    expect(toastText()).toContain('Nouveautés marquées comme lues');
    expect(within(news()).queryByRole('button', { name: 'Tout marquer lu' })).toBeNull();
    expect(writes(calls)).toEqual([]);
    await act(() => vi.advanceTimersByTimeAsync(undoWindow.ms));
    vi.useRealTimers();
    await waitFor(() => expect(writes(calls)).toEqual(['POST /dev/news/read']));
    expect(calls.find((call) => call.method === 'POST')?.body).toEqual({
      prs: ['widgets-432-1c885bfd'],
      issues: ['acme-widgets-9', 'acme-widgets-10'],
      builds: [RUN.id],
    });
    await waitFor(() => expect(calls.filter((call) => call.path.startsWith('/hub/v1/overview')).length).toBeGreaterThan(1));
    expect(titles()).toEqual([HANDOFF]);
  });

  it('brings every row back with « Annuler », sending nothing', async () => {
    undoWindow.ms = 5000;
    const calls = hub();
    await screen.findByRole('region', { name: 'Nouveautés' });
    await userEvent.click(within(news()).getByRole('button', { name: 'Tout marquer lu' }));
    await userEvent.click(within(document.querySelector('.toast-region') as HTMLElement).getByRole('button', { name: 'Annuler' }));
    expect(titles()).toEqual(['Tests', MERGED, CRASH, HANDOFF, CSV]);
    expect(writes(calls)).toEqual([]);
  });

  it('brings the rows back with the error toast when the write fails', async () => {
    const calls = hub({
      'POST /hub/v1/dev/news/read': { status: 429, body: fixtures.errorRateLimited, headers: { 'Retry-After': '1' } },
    });
    await screen.findByRole('region', { name: 'Nouveautés' });
    await userEvent.click(within(news()).getByRole('button', { name: 'Tout marquer lu' }));
    await waitFor(() => expect(writes(calls)).toEqual(['POST /dev/news/read']));
    await waitFor(() => expect(titles()).toEqual(['Tests', MERGED, CRASH, HANDOFF, CSV]));
    expect(within(document.querySelector('.toast-region') as HTMLElement).getByRole('button', { name: 'Réessayer' })).toBeInTheDocument();
  });

  it('shows no « Tout marquer lu » when only a handoff is news', async () => {
    hub({}, (served) => served.news.filter((item) => item.kind === 'handoff'));
    await screen.findByRole('region', { name: 'Nouveautés' });
    expect(titles()).toEqual([HANDOFF]);
    expect(within(news()).queryByRole('button', { name: 'Tout marquer lu' })).toBeNull();
  });
});

describe('News: mark as read, in English', () => {
  it('offers “Mark as read” and “Mark all as read”, and says so in its toast', async () => {
    inEnglish();
    hub();
    const section = await screen.findByRole('region', { name: 'New' });
    expect(within(section).getByRole('button', { name: 'Mark all as read' })).toBeInTheDocument();
    const row = [...section.querySelectorAll('.row')].find((node) => node.querySelector('.row__title')?.textContent === MERGED) as HTMLElement;
    await userEvent.click(within(row).getByRole('button', { name: 'Mark as read' }));
    expect(toastText()).toContain('Marked as read');
    expect(frenchLeft(section, dataStrings(fixtures.overview, RUN))).toEqual([]);
  });
});

describe('newsReadBatches', () => {
  it('cuts the ids at the hub’s limit of 100 of each kind', () => {
    const prs = Array.from({ length: 150 }, (_, n) => `p${n}`);
    const batches = newsReadBatches({ prs, issues: ['i'], builds: [] });
    expect(batches.map((body) => body.prs?.length)).toEqual([100, 50]);
    expect(batches.map((body) => body.issues)).toEqual([['i'], []]);
    expect(newsReadBatches({ prs: [], issues: [], builds: [] })).toEqual([]);
  });
});
