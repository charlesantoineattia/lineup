import { act, screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { timersStore, type KitchenTimer } from '../../shared/timers';
import { dataStrings, frenchLeft, inEnglish } from '../../test/english';
import { fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn } from '../../test/renderApp';

const NOW = new Date('2026-11-26T14:35:00Z').getTime();
const NBSP = ' ';

const spoken: { text: string; lang: string }[] = [];

beforeEach(() => {
  vi.useFakeTimers({ shouldAdvanceTime: true, toFake: ['Date', 'setInterval', 'clearInterval', 'setTimeout', 'clearTimeout'] });
  vi.setSystemTime(NOW);
  spoken.length = 0;
  vi.stubGlobal('SpeechSynthesisUtterance', class {
    lang = '';
    rate = 1;
    constructor(public text: string) {}
  });
  vi.stubGlobal('speechSynthesis', { speak: (utterance: { text: string; lang: string }) => spoken.push({ text: utterance.text, lang: utterance.lang }) });
  inEnglish();
});

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

function timer(partial: Partial<KitchenTimer> & { key: string; label: string }): KitchenTimer {
  return { guide: null, guideId: null, total: 300, end: NOW + 300_000, remaining: null, done: false, created: NOW, ...partial };
}

function open() {
  signIn();
  mockFetch({ 'GET /hub/v1/overview': { body: fixtures.overview } });
  const user = userEvent.setup({ advanceTimers: vi.advanceTimersByTime });
  return { ...renderApp('/timers'), user };
}

const main = () => document.querySelector('main')!;

describe('Timers in English', () => {
  it('shows the empty board and the new timer dialog in English', async () => {
    const { user } = open();
    expect(await screen.findByRole('heading', { level: 1, name: 'Timers' })).toBeInTheDocument();
    expect(screen.getByText('No timer running.')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: `Start the timer Free timer, 3${NBSP}min` })).toBeInTheDocument();
    expect(frenchLeft(main())).toEqual([]);

    await user.click(screen.getByRole('button', { name: 'Other duration…' }));
    const dialog = screen.getByRole('dialog', { name: 'New timer' });
    expect(within(dialog).getByRole('textbox', { name: 'Name' })).toBeInTheDocument();
    expect(frenchLeft(dialog)).toEqual([]);
    await user.click(within(dialog).getByRole('button', { name: 'Start' }));
    const labels = [...document.querySelectorAll('.timer-row__label')].map((node) => node.textContent);
    expect(labels).toEqual([`Timer 5${NBSP}min`]);
  });

  it('shows running, paused and ringing timers in English, and speaks in English', async () => {
    const data = [
      timer({ key: 'poulet-riz-brocoli:1', label: 'Riz', guide: 'Poulet, riz et brocoli', guideId: 'poulet-riz-brocoli', total: 660, end: NOW + 400_000 }),
      timer({ key: 'free:b', label: 'Pâtes', end: null, remaining: 200 }),
      timer({ key: 'free:a', label: 'Thé', total: 180, end: NOW + 2_000 }),
    ];
    timersStore.set(data);
    open();
    await screen.findByText('Thé', { selector: '.timer-row__label' });
    await act(() => vi.advanceTimersByTimeAsync(2_500));

    expect(screen.getByRole('heading', { name: /Time’s up/ })).toBeInTheDocument();
    expect(screen.getAllByText(/Paused/).length).toBeGreaterThan(0);
    expect(screen.getAllByRole('button', { name: 'Stop' }).length).toBeGreaterThan(0);
    expect(document.querySelector('.toast-region')?.textContent).toContain('Thé: time’s up!');
    expect(spoken).toEqual([{ text: 'Thé, time’s up', lang: expect.stringMatching(/^en/) }]);
    expect(frenchLeft(main(), dataStrings(data))).toEqual([]);
  });
});
