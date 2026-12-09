import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { aboutStore } from '../../shared/assistant';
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
  aboutStore.set({ assistant_name: 'Sam', languages: ['fr', 'en'] });
});

const [samRule, kimRule, billsRule, flagRule] = fixtures.mailRules.rules;
const [offer] = fixtures.mailRules.offers;

function open(routes: MockRoutes = {}) {
  signIn();
  const calls = mockFetch({
    'GET /hub/v1/overview': { body: fixtures.overview },
    'GET /hub/v1/mail/automations/rules': { body: fixtures.mailRules },
    'GET /hub/v1/mail/automations/activity': { body: fixtures.mailActivity },
    ...routes,
  });
  return { ...renderApp('/mails'), calls };
}

const writes = (calls: ReturnType<typeof mockFetch>) => calls.filter((call) => call.method !== 'GET');
const rule = (id: string) => screen.getByTestId(`rule-${id}`);
const action = (id: string) => screen.getByTestId(`action-${id}`);
const toastText = () => document.querySelector('.toast-region')?.textContent ?? '';

describe('Mails', () => {
  it('lists the rules, the offer and the last 30 days, in the app’s language', async () => {
    const { calls } = open();
    expect(await screen.findByRole('heading', { level: 1, name: 'Mails' })).toBeInTheDocument();
    expect(screen.getByText('Ce que Sam fait seul sur tes mails.')).toBeInTheDocument();
    await screen.findByTestId(`rule-${samRule!.id}`);

    expect(rule(samRule!.id).textContent).toContain('Les mails à ranger dans « Locataires/Sam Lee » y vont sans demander');
    expect(rule(samRule!.id).textContent).toContain('6 mails');
    // A sender's rule never files by itself for now: it says so.
    expect(within(rule(kimRule!.id)).getByText('Proposé à chaque fois')).toBeInTheDocument();
    expect(rule(kimRule!.id).textContent).toContain('chacun de ses mails t’est proposé d’un tap');
    expect(within(rule(samRule!.id)).queryByText('Proposé à chaque fois')).toBeNull();
    expect(rule(samRule!.id).textContent).toContain("Dernier : « Fuite sous l'évier » de Sam Lee <sam@example.com>");
    expect(within(rule(flagRule!.id)).getByText('En pause')).toBeInTheDocument();
    expect(within(rule(flagRule!.id)).getByRole('switch')).not.toBeChecked();
    expect(within(rule(billsRule!.id)).getByRole('switch')).toBeChecked();

    expect(screen.getByText(offer!.question)).toBeInTheDocument();
    expect(screen.getByRole('heading', { name: 'Activité · 30 jours' })).toBeInTheDocument();
    const [newest, , , , undone] = fixtures.mailActivity.activity;
    expect(action(newest!.id).textContent).toContain('Facture internet de novembre');
    expect(action(newest!.id).textContent).toContain('Rangé dans « Factures »');
    expect(within(action(undone!.id)).getByText('Annulé')).toBeInTheDocument();
    expect(within(action(undone!.id)).queryByRole('button', { name: 'Annuler' })).toBeNull();
    // The hub writes the sentences in the language asked.
    expect(calls.find((call) => call.path.startsWith('/hub/v1/mail/automations/rules'))?.path).toContain('lang=fr');
  });

  it('pauses a rule and resumes it', async () => {
    const paused = { rule: { ...clone(billsRule!), enabled: false } };
    const { calls } = open({ [`PATCH /hub/v1/mail/automations/rules/${billsRule!.id}`]: { body: paused } });
    await screen.findByTestId(`rule-${billsRule!.id}`);

    await userEvent.click(within(rule(billsRule!.id)).getByRole('switch'));

    await waitFor(() => expect(writes(calls)).toHaveLength(1));
    expect(writes(calls)[0]).toMatchObject({ method: 'PATCH', body: { enabled: false } });
    expect(writes(calls)[0]!.path).toContain(`/mail/automations/rules/${billsRule!.id}`);
    await waitFor(() => expect(toastText()).toContain('Règle en pause'));
  });

  it('asks before deleting a rule, and deletes it only on the confirmation', async () => {
    const { calls } = open({ ['DELETE /hub/v1/mail/automations/rules/' + samRule!.id]: { status: 204 } });
    await screen.findByTestId(`rule-${samRule!.id}`);

    await userEvent.click(within(rule(samRule!.id)).getByRole('button', { name: 'Supprimer' }));
    const dialog = await screen.findByRole('alertdialog');
    expect(dialog.textContent).toContain('Supprimer cette règle');
    expect(dialog.textContent).toContain(samRule!.rule);
    await userEvent.click(within(dialog).getByRole('button', { name: 'Annuler' }));
    expect(writes(calls)).toEqual([]);

    await userEvent.click(within(rule(samRule!.id)).getByRole('button', { name: 'Supprimer' }));
    await userEvent.click(within(await screen.findByRole('alertdialog')).getByRole('button', { name: 'Supprimer' }));

    await waitFor(() => expect(writes(calls)).toHaveLength(1));
    expect(writes(calls)[0]).toMatchObject({ method: 'DELETE' });
    await waitFor(() => expect(toastText()).toContain('Règle supprimée'));
  });

  it('answers an offer with « Toujours », once', async () => {
    const created = { rule: { ...clone(samRule!), id: 'g_0000aaaa', sender: 'jo@example.com' } };
    const { calls } = open({ ['POST /hub/v1/mail/automations/offers/' + offer!.id]: { status: 200, body: created } });
    await screen.findByText(offer!.question);

    await userEvent.click(screen.getByRole('button', { name: 'Toujours' }));

    await waitFor(() => expect(writes(calls)).toHaveLength(1));
    expect(writes(calls)[0]).toMatchObject({ method: 'POST', body: { accept: true } });
    expect(writes(calls)[0]!.headers.get('Idempotency-Key')).toBeTruthy();
    await waitFor(() => expect(toastText()).toContain('Règle créée'));
  });

  it('undoes a filing, and says so', async () => {
    const [newest] = fixtures.mailActivity.activity;
    const back = { action: { ...clone(newest!), undoable: false, undone_at: '2026-11-26T14:35:00Z' } };
    const { calls } = open({ [`POST /hub/v1/mail/automations/activity/${newest!.id}/undo`]: { body: back } });
    await screen.findByTestId(`action-${newest!.id}`);

    await userEvent.click(within(action(newest!.id)).getByRole('button', { name: 'Annuler' }));

    await waitFor(() => expect(writes(calls)).toHaveLength(1));
    expect(writes(calls)[0]!.path).toContain(`/mail/automations/activity/${newest!.id}/undo`);
    await waitFor(() => expect(toastText()).toContain('Remis à sa place'));
  });

  it('says when nothing was done and no rule exists yet', async () => {
    open({
      'GET /hub/v1/mail/automations/rules': { body: { applying: false, rules: [], offers: [] } },
      'GET /hub/v1/mail/automations/activity': { body: { days: 30, activity: [] } },
    });
    expect(await screen.findByText('Aucune règle pour l’instant.')).toBeInTheDocument();
    expect(screen.getByText('Rien de fait seul ces 30 derniers jours.')).toBeInTheDocument();
    expect(document.querySelector('.banner')?.textContent).toContain('Les accords permanents sont en pause');
    expect(screen.getByRole('link', { name: 'Autorisations' })).toHaveAttribute('href', '/lineup/settings/approvals');
  });

  it('is hidden on a hub that does not serve it', async () => {
    aboutStore.set({ assistant_name: 'Sam', languages: ['fr', 'en'], features: ['tasks'] });
    open();
    expect(await screen.findByText(/coupé/)).toBeInTheDocument();
    expect(screen.queryByRole('link', { name: 'Mails' })).toBeNull();
  });
});
