import { screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { dataStrings, frenchLeft, inEnglish } from '../../test/english';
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
});

function open(path: string, routes: MockRoutes = {}) {
  signIn();
  inEnglish();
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

const main = () => document.querySelector('main') as HTMLElement;
const french = (...bodies: unknown[]) => frenchLeft(main(), dataStrings(fixtures.overview, ...bodies));
const row = (id: string) => document.querySelector(`[data-testid="${id}"]`) as HTMLElement;
const section = (name: string) => screen.getByRole('region', { name }) as HTMLElement;

describe('Portrait in English', () => {
  it('shows the portrait to read, the adopted one, what is kept and the habits', async () => {
    open('/portrait');
    await screen.findByText('New portrait to read');
    expect(screen.getByText(/^What Sam knows about you today\./)).toBeInTheDocument();
    expect(section('New portrait to read').textContent).toContain('Written last night, from your latest conversations.');
    expect(section('Your portrait').textContent).toContain('Adopted on November 19');
    expect(screen.getByRole('link', { name: '1 thing learned at night, to keep if you like' })).toBeInTheDocument();
    expect(section('Your habits').textContent).toContain('Right 13 times out of 20 over the last 14 days');
    expect(french(fixtures.portrait)).toEqual([]);
  });

  it('asks before refusing, and rewords a line in a dialog', async () => {
    open('/portrait');
    await screen.findByText('New portrait to read');
    await userEvent.click(screen.getByRole('button', { name: 'Refuse' }));
    expect(screen.getByRole('alertdialog', { name: 'Refuse this portrait?' })).toBeInTheDocument();
    expect(french(fixtures.portrait)).toEqual([]);
    await userEvent.click(within(screen.getByRole('alertdialog')).getByRole('button', { name: 'Cancel' }));

    await userEvent.click(within(row('line-p_c3d4e5f6a1b2')).getByRole('button', { name: 'Reword' }));
    expect(screen.getByRole('dialog', { name: 'Reword' })).toBeInTheDocument();
    expect(french(fixtures.portrait)).toEqual([]);
  });

  it('shows everything kept, with its search, on a screen of its own', async () => {
    const answer = clone(fixtures.portrait);
    answer.memory!.facts = Array.from({ length: 23 }, (_, n) => ({
      id: `f_${String(n).padStart(12, '0')}`,
      text: `Fait numéro ${n}`,
      since: `2026-11-${String(n + 1).padStart(2, '0')}`,
      until: null,
    }));
    open('/portrait/facts', { 'GET /hub/v1/portrait': { body: answer } });
    expect(await screen.findByRole('heading', { level: 1, name: 'Kept about you' })).toBeInTheDocument();
    expect(await screen.findByRole('searchbox', { name: 'Search what is kept' })).toBeInTheDocument();
    expect(document.querySelector('.settings__back')).toHaveTextContent('Portrait');
    expect(french(answer)).toEqual([]);
  });

  it('shows every guess checked on a screen of its own', async () => {
    open('/portrait/guesses');
    expect(await screen.findByRole('heading', { level: 1, name: 'Checked on the days before' })).toBeInTheDocument();
    expect(french(fixtures.portrait)).toEqual([]);
  });

  it('says when nothing is kept or adopted yet', async () => {
    const answer = clone(fixtures.portrait);
    answer.memory = { facts: [], unavailable: false };
    answer.portrait = { waiting: null, adopted: null };
    answer.guesses = null;
    answer.to_keep = [];
    open('/portrait', { 'GET /hub/v1/portrait': { body: answer } });
    expect(await screen.findByText('Nothing kept yet. Say “remember that…” in the chat.')).toBeInTheDocument();
    expect(screen.getByText(/^No portrait yet\. Once a week, Sam writes one/)).toBeInTheDocument();
    expect(french(answer)).toEqual([]);
  });
});

describe('Dreams in English', () => {
  it('shows each night with what it left and what to do with it', async () => {
    open('/dreams');
    const last = await screen.findByRole('article', { name: 'Last night' });
    expect(screen.getByRole('heading', { level: 1, name: 'Dreams' })).toBeInTheDocument();
    expect(last.textContent).toContain('Told today at 08:02');
    expect(within(within(last).getByRole('group', { name: 'The dream' })).getByRole('button', { name: 'Useful' })).toBeInTheDocument();
    expect(within(last).getByText('Sam will remember it with every request.')).toBeInTheDocument();
    expect(french(fixtures.dreams)).toEqual([]);
  });

  it('says when no night left anything, and when last night left nothing', async () => {
    const none = { today: '2026-11-26', last_night: null, nights: [], ideas: false };
    open('/dreams', { 'GET /hub/v1/dreams': { body: none } });
    expect(await screen.findByText(/^No dreams yet\. Every night, Sam thinks back over your day/)).toBeInTheDocument();
    expect(french(none)).toEqual([]);
  });

  it('says last night left nothing, above the nights before', async () => {
    const answer = clone(fixtures.dreams);
    answer.last_night = null;
    answer.nights = answer.nights.filter((night) => night.night !== '2026-11-25');
    open('/dreams', { 'GET /hub/v1/dreams': { body: answer } });
    expect(await screen.findByText('Nothing last night worth telling.')).toBeInTheDocument();
    expect(french(answer)).toEqual([]);
  });
});
