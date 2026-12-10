import { act, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { devFixtures } from '../features/dev/testFixtures';
import { aboutStore } from '../shared/assistant';
import { fixtures } from '../test/fixtures';
import { mockFetch, renderApp, signIn } from '../test/renderApp';

afterEach(() => {
  vi.unstubAllGlobals();
});

async function openToday() {
  signIn();
  const calls = mockFetch({
    'GET /hub/v1/overview': { body: fixtures.overview },
    'POST /hub/v1/refresh': {
      status: 202,
      body: { refreshing: ['notes', 'github'], skipped: { ado: 'pc_only' }, pending: [], sources: {} },
    },
  });
  const view = renderApp('/today');
  await screen.findByRole('heading', { level: 1, name: '13 choses t’attendent.' });
  return { ...view, calls };
}

describe('Shell', () => {
  it('lists the places with their "needs you" counts', async () => {
    await openToday();
    const sidebar = screen.getByRole('complementary', { name: 'Barre latérale' });
    const today = within(sidebar).getByRole('link', { name: /Aujourd’hui/ });
    expect(today).toHaveAttribute('aria-current', 'page');
    expect(today).toHaveTextContent('13');
    expect(within(sidebar).getByRole('link', { name: /Pull requests/ })).toHaveTextContent('4');
    expect(within(sidebar).getByRole('link', { name: /Handoffs/ })).toHaveTextContent('3');
    expect(within(sidebar).getAllByRole('link', { name: /Rappels/ })[1]).toHaveTextContent('3');
    expect(within(sidebar).getByText(/À jour/)).toBeInTheDocument();
    // Réglages by its name, the device as its detail.
    expect(within(sidebar).getByRole('link', { name: /^Réglages/ })).toHaveTextContent('PC');
  });

  it('switches the scope with the picker and with Ctrl+1 2 3', async () => {
    await openToday();
    await userEvent.click(screen.getByRole('radio', { name: 'Pro' }));
    expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('10 choses t’attendent.');
    // The hidden space keeps a dot for what waits there.
    expect(screen.getByRole('radio', { name: 'Perso, 3 éléments à traiter' })).toBeInTheDocument();
    await userEvent.keyboard('{Control>}3{/Control}');
    expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('3 choses t’attendent.');
    await userEvent.keyboard('{Control>}1{/Control}');
    expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('13 choses t’attendent.');
  });

  it('leaves a space the hub serves nothing of out of the picker, as out of the sidebar', async () => {
    window.localStorage.setItem('lineup.scope', 'pro');
    aboutStore.set({ assistant_name: 'Sam', languages: ['fr'], features: ['chat', 'guides', 'meals'] });
    signIn();
    mockFetch({ 'GET /hub/v1/overview': { body: fixtures.overview } });
    renderApp('/today');
    const picker = await screen.findByRole('radiogroup', { name: /./ });
    expect(within(picker).getAllByRole('radio').map((radio) => radio.textContent)).toEqual(['Tout', 'Perso']);
    // "Pro", remembered from before, falls back on Tout: no choice is left unchecked.
    await waitFor(() => expect(within(picker).getByRole('radio', { name: 'Tout' })).toHaveAttribute('aria-checked', 'true'));
    expect(window.localStorage.getItem('lineup.scope')).toBe('all');
    const sidebar = screen.getByRole('complementary', { name: 'Barre latérale' });
    expect(within(sidebar).queryByRole('button', { name: 'Pro' })).toBeNull();
    expect(within(sidebar).getByRole('button', { name: 'Perso' })).toBeInTheDocument();
    within(picker).getByRole('radio', { name: 'Tout' }).focus();
    await userEvent.keyboard('{ArrowRight}');
    expect(within(picker).getByRole('radio', { name: 'Perso' })).toHaveAttribute('aria-checked', 'true');
    await userEvent.keyboard('{ArrowRight}');
    expect(within(picker).getByRole('radio', { name: 'Tout' })).toHaveAttribute('aria-checked', 'true');
  });

  it('moves between rows with J and K', async () => {
    await openToday();
    await userEvent.keyboard('j');
    expect(document.activeElement).toHaveAttribute('href', '/lineup/run/b_96f8c7ec');
    await userEvent.keyboard('j');
    expect(document.activeElement).toHaveAttribute('href', '/lineup/handoff/2026-11-26-upgrade-deps');
    await userEvent.keyboard('k');
    expect(document.activeElement).toHaveAttribute('href', '/lineup/run/b_96f8c7ec');
  });

  it('opens the palette with Ctrl+K and goes to a place', async () => {
    const { router } = await openToday();
    await userEvent.keyboard('{Control>}k{/Control}');
    const palette = screen.getByRole('dialog', { name: 'Palette de commandes' });
    await userEvent.type(within(palette).getByRole('textbox'), 'tache');
    await userEvent.keyboard('{Enter}');
    expect(await screen.findByRole('heading', { level: 1, name: 'Tâches de Sam' })).toBeInTheDocument();
    expect(router.state.location.pathname).toBe('/lineup/tasks');
  });

  it('refreshes the sources and says Azure DevOps follows from a computer', async () => {
    const { calls } = await openToday();
    await userEvent.click(screen.getByRole('button', { name: 'Actualiser' }));
    expect(await screen.findByText('Actualisé. Azure DevOps se met à jour depuis l’ordinateur qui y a accès.')).toBeInTheDocument();
    const refresh = calls.find((call) => call.path === '/hub/v1/refresh')!;
    expect(refresh.method).toBe('POST');
    await waitFor(() => expect(calls.filter((call) => call.path.startsWith('/hub/v1/overview')).length).toBe(2));
  });

  it('opens a deep link on its feature page', async () => {
    signIn();
    mockFetch({ 'GET /hub/v1/overview': { body: fixtures.overview }, 'GET /hub/v1/dev': { body: devFixtures.dev } });
    renderApp('/pr/widgets-412-117f2240');
    expect(await screen.findByRole('heading', { level: 1, name: 'Pull requests' })).toBeInTheDocument();
    expect(
      await screen.findByRole('heading', { level: 1, name: 'fix(importer): read the statement dates in Europe/Paris' }),
    ).toBeInTheDocument();
  });

  it('goes back from an item to where it was opened from', async () => {
    const { router } = await openToday();
    mockFetch({ 'GET /hub/v1/overview': { body: fixtures.overview }, 'GET /hub/v1/dev': { body: devFixtures.dev } });
    await userEvent.click(screen.getAllByRole('link', { name: /Release/ })[0]!);
    const back = await screen.findByRole('link', { name: 'Aujourd’hui' });
    expect(back).toHaveClass('list-detail__back');
    await userEvent.click(back);
    expect(router.state.location.pathname).toBe('/lineup/today');
  });

  it('goes back to the list, named as such, from an item opened from another of the same place', async () => {
    signIn();
    mockFetch({ 'GET /hub/v1/overview': { body: fixtures.overview }, 'GET /hub/v1/dev': { body: devFixtures.dev } });
    const { router } = renderApp('/pr/widgets-412-117f2240');
    await screen.findByRole('heading', { level: 1, name: 'fix(importer): read the statement dates in Europe/Paris' });
    await act(() => router.navigate('/pr/widgets-413-dd18ed08'));
    const back = await screen.findByRole('link', { name: 'Pull requests' });
    expect(back).toHaveClass('list-detail__back');
    expect(back).toHaveAttribute('href', '/lineup/pr');
    await userEvent.click(back);
    expect(router.state.location.pathname).toBe('/lineup/pr');
  });

  describe('on a phone', () => {
    function narrow() {
      const real = window.matchMedia;
      vi.stubGlobal('matchMedia', (query: string) => ({ ...real(query), matches: query === '(max-width: 760px)' }));
    }

    it('has the iPhone\'s tabs instead of the sidebar, and Réglages behind the gear of Aujourd\'hui', async () => {
      narrow();
      await openToday();
      expect(screen.queryByRole('complementary', { name: 'Barre latérale' })).toBeNull();
      const tabs = screen.getByRole('navigation', { name: 'Onglets' });
      expect(within(tabs).getAllByRole('link').map((link) => link.querySelector('.tabbar__label')?.textContent)).toEqual([
        'Aujourd’hui',
        'Sam',
        'Pro',
        'Perso',
        'Recherche',
      ]);
      expect(within(tabs).getByRole('link', { name: 'Aujourd’hui, 13' })).toHaveAttribute('aria-current', 'page');
      expect(screen.getByRole('radiogroup')).toBeInTheDocument();
      expect(screen.getByRole('link', { name: 'Réglages' })).toHaveAttribute('href', '/lineup/settings');
    });

    it('says on Aujourd\'hui when the sync failed, and in Réglages how fresh the data is', async () => {
      narrow();
      const { router } = await openToday();
      expect(screen.queryByText(/Synchro en échec/)).toBeNull();
      expect(screen.queryByText(/^À jour · /)).toBeNull();
      await act(() => router.navigate('/settings'));
      expect(await screen.findByText(/^À jour · /)).toBeInTheDocument();
      await act(() => router.navigate('/today'));
      mockFetch({
        'GET /hub/v1/overview': { status: 500, body: { code: 'internal', detail: 'Boom.' } },
        'POST /hub/v1/refresh': { status: 202, body: { refreshing: [], skipped: {}, pending: [], sources: {} } },
      });
      await userEvent.click(screen.getByRole('button', { name: 'Actualiser' }));
      expect(await screen.findByText(/Synchro en échec/)).toBeInTheDocument();
    });

    it('opens the Pro hub on its places, with what needs you, and keeps the tab while a place is open', async () => {
      narrow();
      const { router } = await openToday();
      const tabs = screen.getByRole('navigation', { name: 'Onglets' });
      await userEvent.click(within(tabs).getByRole('link', { name: 'Pro' }));
      expect(await screen.findByRole('heading', { level: 1, name: 'Pro' })).toBeInTheDocument();
      // The scope picker only where it changes the content; Réglages only on Aujourd'hui.
      expect(screen.queryByRole('radiogroup')).toBeNull();
      expect(screen.queryByRole('link', { name: 'Réglages' })).toBeNull();
      const pullRequests = screen.getByRole('link', { name: /Pull requests/ });
      expect(pullRequests).toHaveTextContent('Tes PR et leur CI');
      expect(pullRequests).toHaveTextContent('4');
      expect(screen.getByRole('link', { name: /Savoir/ })).toBeInTheDocument();
      await userEvent.click(pullRequests);
      expect(router.state.location.pathname).toBe('/lineup/pr');
      expect(within(tabs).getByRole('link', { name: 'Pro' })).toHaveAttribute('aria-current', 'page');
    });
  });
});
