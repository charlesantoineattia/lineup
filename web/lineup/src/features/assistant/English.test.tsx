import { screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { dataStrings, frenchLeft, inEnglish } from '../../test/english';
import { clone, fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn, type MockRoutes } from '../../test/renderApp';

const NOW = new Date('2026-11-26T14:35:00Z'); // a Thursday, 15:35 in Paris

beforeEach(() => {
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(NOW);
  inEnglish();
});

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

function open(path: string, routes: MockRoutes = {}) {
  signIn();
  mockFetch({
    'GET /hub/v1/overview': { body: fixtures.overview },
    'GET /hub/v1/reminders': { body: fixtures.reminders },
    'GET /hub/v1/handoffs': { body: fixtures.handoffs },
    ...routes,
  });
  return renderApp(path);
}

const toastText = () => document.querySelector('.toast-region')?.textContent ?? '';

describe('“Send to Sam…” in English', () => {
  it('prepares a reminder’s message in English', async () => {
    open('/reminder/2026-11-20-appeler-le-comptable');
    await screen.findByRole('heading', { level: 2, name: 'Appeler le comptable' });
    await userEvent.click(screen.getByRole('button', { name: 'Send to Sam…' }));
    const dialog = screen.getByRole('dialog', { name: 'Send to Sam' });
    const message = within(dialog).getByRole('textbox', { name: 'Message to Sam' }) as HTMLTextAreaElement;
    const lines = message.value.split('\n');
    expect(lines[0]).toBe('Take care of this reminder: “Appeler le comptable”');
    expect(lines[1]).toMatch(/^When: Thursday,? (26 November|November 26) at 9:00/);
    expect(lines[2]).toBe('The reminder, as written:');
    expect(dialog).toHaveTextContent('Sam gets it as if you wrote it in the chat, and answers there.');
    expect(frenchLeft(dialog, dataStrings(fixtures.reminders))).toEqual([]);
  });

  it('says the reminder was shortened, and that Sam has no chat', async () => {
    const list = clone(fixtures.reminders);
    list.reminders[2]!.details = Array.from({ length: 100 }, (_, i) => `Point ${i}${'.'.repeat(30)}`).join('\n');
    open('/reminder/2026-11-20-appeler-le-comptable', {
      'GET /hub/v1/reminders': { body: list },
      'POST /hub/v1/assistant/requests': { status: 503, body: fixtures.errorDisabled },
    });
    await screen.findByRole('heading', { level: 2, name: 'Appeler le comptable' });
    await userEvent.click(screen.getByRole('button', { name: 'Send to Sam…' }));
    const dialog = screen.getByRole('dialog', { name: 'Send to Sam' });
    expect(dialog.textContent).toMatch(/The reminder’s text was shortened to fit in 2.000 characters\./);
    expect(frenchLeft(dialog, dataStrings(list))).toEqual([]);
    await userEvent.click(within(dialog).getByRole('button', { name: /Send/ }));
    await vi.waitFor(() => expect(toastText()).toContain('No chat is connected on the server: Sam can’t answer.'));
  });

  it('prepares a handoff’s message in English', async () => {
    open('/handoff/2026-11-24-salon-ideas');
    await screen.findByRole('heading', { level: 2, name: 'Idées pour le salon' });
    await userEvent.click(within(document.querySelector('.state-card') as HTMLElement).getByRole('button', { name: 'Send to Sam…' }));
    const dialog = screen.getByRole('dialog', { name: 'Send to Sam' });
    const message = within(dialog).getByRole('textbox', { name: 'Message to Sam' }) as HTMLTextAreaElement;
    expect(message.value.split('\n').slice(0, 2)).toEqual(['Take care of this handoff: “Idées pour le salon”', 'The handoff, as written:']);
    // The note's body is quoted line by line: each of its lines is the hub's text.
    const body = fixtures.handoffs.handoffs.find((h) => h.id === '2026-11-24-salon-ideas')!.body;
    expect(frenchLeft(dialog, dataStrings(fixtures.handoffs), body.split('\n'))).toEqual([]);
  });
});
