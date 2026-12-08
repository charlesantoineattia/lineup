import { screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { dataStrings, frenchLeft, inEnglish } from '../../test/english';
import { fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn, type MockRoutes } from '../../test/renderApp';

const NOW = new Date('2026-11-26T14:35:00Z'); // 15:35 in Paris, the fixtures' day

beforeEach(() => {
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(NOW);
  inEnglish();
});

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

function open(routes: MockRoutes = {}) {
  signIn();
  mockFetch({
    'GET /hub/v1/overview': { body: fixtures.overview },
    'GET /hub/v1/tasks': { body: fixtures.tasks },
    ...routes,
  });
  return renderApp('/tasks');
}

const main = () => document.querySelector('main')!;
const rowOf = (title: string) =>
  [...document.querySelectorAll('.task-row')].find((node) => node.querySelector('.row__title')?.textContent === title) as HTMLElement;

describe('Sam’s tasks in English', () => {
  it('lists today, upcoming and done tasks, a row unfolded', async () => {
    open();
    expect(await screen.findByRole('heading', { level: 1, name: 'Sam’s tasks' })).toBeInTheDocument();
    await screen.findByRole('region', { name: /Today/ });
    expect(screen.getByRole('region', { name: /Upcoming/ })).toBeInTheDocument();
    const briefing = rowOf('Briefing du matin');
    expect(briefing.textContent).toContain('every day·next: tomorrow');
    expect(briefing.textContent).toContain('digest of 2');
    expect(rowOf('Colis en attente').textContent).toContain('in “Briefing du matin”');
    expect(screen.getByText('Tasks are written by asking Sam.')).toBeInTheDocument();

    await userEvent.click(within(rowOf('Bilan du soir')).getByRole('button', { name: /Bilan du soir/ }));
    expect(screen.getByRole('button', { name: 'Skip today' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Cancel task' })).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: /^Done/ }));
    expect(rowOf("Vérifier l'avis d'impôt").textContent).toMatch(/done (15 Nov|Nov 15)/);
    expect(frenchLeft(main(), dataStrings(fixtures.tasks, fixtures.overview))).toEqual([]);
  });

  it('says when nothing is planned', async () => {
    open({ 'GET /hub/v1/tasks': { body: fixtures.tasksEmpty } });
    expect(await screen.findByText('No tasks planned.')).toBeInTheDocument();
    expect(document.querySelector('.tasks__empty')?.textContent).toContain('Ask Sam to take care of it: the task is written here.');
    expect(frenchLeft(main(), dataStrings(fixtures.tasksEmpty, fixtures.overview))).toEqual([]);
  });
});
