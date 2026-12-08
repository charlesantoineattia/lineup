import { screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { Advice } from '../../api/meals';
import { dataStrings, frenchLeft, inEnglish } from '../../test/english';
import { clone, fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn } from '../../test/renderApp';

const NOW = new Date('2026-11-26T14:35:00Z');
const NBSP = ' ';

const advice: Advice = {
  balanced: false,
  headline: 'Il manque des légumes',
  summary: 'Assez de protéines.',
  suggestions: [
    { text: 'Ajoute une poêlée de légumes au dîner.', recipe: null },
    { text: 'Un dal de lentilles pour finir la journée.', recipe: { id: 'dal-lentilles', title: 'Dal de lentilles corail' } },
  ],
  at: '2026-11-26T13:20:00Z',
  fresh: true,
};

beforeEach(() => {
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(NOW);
  inEnglish();
});

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

function open(body: unknown) {
  signIn();
  mockFetch({
    'GET /hub/v1/overview': { body: fixtures.overview },
    'GET /hub/v1/meals': { body },
  });
  renderApp('/meals');
}

const main = () => document.querySelector('main')!;

describe('Food journal in English', () => {
  it('shows a day with meals, its advice and the days before', async () => {
    const body = { ...clone(fixtures.meals), advice, advising: false };
    open(body);
    await screen.findByText('Poulet, riz basmati, brocoli');
    await screen.findByRole('region', { name: 'Sam’s advice' });
    expect(screen.getByRole('heading', { level: 1, name: 'Today' })).toBeInTheDocument();
    expect(main()).toHaveTextContent('Sam estimated 2 of 3 meals.');
    expect(main().textContent).toContain(`100 to 125${NBSP}g`);
    expect(screen.getByRole('region', { name: 'Previous days' })).toBeInTheDocument();
    expect(frenchLeft(main(), dataStrings(body))).toEqual([]);
  });

  it('says what to do on an empty today', async () => {
    const body = { ...fixtures.mealsEmpty, date: '2026-11-26' };
    open(body);
    expect(await screen.findByText('A photo is enough: Sam takes care of the rest.')).toBeInTheDocument();
    expect(frenchLeft(main(), dataStrings(body))).toEqual([]);
  });

  it('opens the calendar in English', async () => {
    open(fixtures.meals);
    await screen.findByText('Poulet, riz basmati, brocoli');
    await userEvent.click(screen.getByRole('button', { name: 'Calendar' }));
    const calendar = screen.getByRole('dialog', { name: 'Calendar' });
    expect(calendar).toHaveTextContent('November 2026');
    expect(frenchLeft(calendar, dataStrings(fixtures.meals))).toEqual([]);
  });

  it('opens the meal sheet and the correction in English', async () => {
    open(fixtures.meals);
    await screen.findByText('Poulet, riz basmati, brocoli');
    await userEvent.click(screen.getByRole('button', { name: 'Note without a photo' }));
    const sheet = await screen.findByRole('dialog', { name: 'New meal' });
    expect(frenchLeft(sheet, dataStrings(fixtures.meals))).toEqual([]);
    await userEvent.click(within(sheet).getByRole('button', { name: 'Cancel' }));

    const card = screen.getByText("Skyr, flocons d'avoine, myrtilles").closest('article')!;
    await userEvent.click(within(card).getByRole('button', { name: 'Meal actions' }));
    await userEvent.click(screen.getByRole('menuitem', { name: 'Correct the estimate…' }));
    const dialog = await screen.findByRole('dialog', { name: 'Correct the estimate' });
    expect(within(dialog).getByLabelText('Protein')).toBeInTheDocument();
    expect(frenchLeft(dialog, dataStrings(fixtures.meals))).toEqual([]);
  });
});
