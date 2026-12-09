import { screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { dataStrings, frenchLeft, inEnglish } from '../../test/english';
import { fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn } from '../../test/renderApp';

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

const main = () => document.querySelector('main')!;

describe('Mail in English', () => {
  it('lists the rules, the offer and the activity with the hub’s English sentences', async () => {
    signIn();
    const calls = mockFetch({
      'GET /hub/v1/overview': { body: fixtures.overview },
      'GET /hub/v1/mail/automations/rules': { body: fixtures.mailRulesEn },
      'GET /hub/v1/mail/automations/activity': { body: fixtures.mailActivityEn },
    });
    renderApp('/mails');
    expect(await screen.findByRole('heading', { level: 1, name: 'Mail' })).toBeInTheDocument();
    const [sam, kim] = fixtures.mailRulesEn.rules;
    const row = await screen.findByTestId(`rule-${sam!.id}`);
    expect(row.textContent).toContain('Emails filed in “Locataires/Sam Lee” go there without asking');
    expect(row.textContent).toContain('6 emails');
    expect(screen.getByTestId(`rule-${kim!.id}`).textContent).toContain('Proposed each time');
    expect(screen.getByRole('button', { name: 'Always' })).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Activity · 30 days' })).toBeInTheDocument();
    expect(screen.getAllByRole('button', { name: 'Undo' }).length).toBeGreaterThan(0);
    expect(calls.find((call) => call.path.startsWith('/hub/v1/mail/automations/rules'))?.path).toContain('lang=en');

    await userEvent.click(within(row).getByRole('button', { name: 'Delete' }));
    expect(await screen.findByRole('alertdialog')).toHaveTextContent('Delete this rule?');
    expect(frenchLeft(main(), dataStrings(fixtures.mailRulesEn, fixtures.mailActivityEn, fixtures.overview))).toEqual([]);
  });
});
