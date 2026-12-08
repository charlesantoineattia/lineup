import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { LocationZone, ZoneTask } from '../../api/location';
import { aboutStore } from '../../shared/assistant';
import { clone, fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn, type MockRoutes } from '../../test/renderApp';
import { keptChoices } from './placesModel';

const NNBSP = ' ';

afterEach(() => {
  vi.unstubAllGlobals();
});

function open(routes: MockRoutes = {}, path = '/places') {
  signIn();
  const calls = mockFetch({
    'GET /hub/v1/overview': { body: fixtures.overview },
    'GET /hub/v1/location/zones': { body: fixtures.locationZones },
    'GET /hub/v1/location/tasks': { body: fixtures.locationTasks },
    'GET /hub/v1/location/settings': { body: fixtures.locationSettings },
    ...routes,
  });
  return { ...renderApp(path), calls };
}

const writes = (calls: ReturnType<typeof mockFetch>) =>
  calls.filter((call) => call.method !== 'GET').map((call) => [call.method, call.path, call.body]);
const region = (name: string) => screen.getByRole('region', { name }) as HTMLElement;
const toastText = () => document.querySelector('.toast-region')?.textContent ?? '';
const task = (id: string) => fixtures.locationTasks.tasks.find((entry) => entry.id === id)!;

describe('Lieux', () => {
  it('lists every place with the tasks waiting for it, and where each place comes from', async () => {
    open();
    expect(await screen.findByRole('heading', { level: 1, name: 'Lieux' })).toBeInTheDocument();
    await screen.findByRole('heading', { name: 'Maison' });

    const home = region('Maison');
    expect(home.textContent).toContain('Vérifier la maison');
    expect(home.textContent).toContain('Intégrée à l’assistant');
    expect(home.textContent).toContain('Arrosage');
    expect(home.textContent).toContain('Quand je pars de Maison');
    expect(home.textContent).toMatch(/Ta maison, rayon de 200\sm\./);
    // The departure check only has its switch; home is not edited here.
    expect(within(home).queryByRole('button', { name: /Vérifier la maison/ })).toBeNull();
    expect(within(home).queryByRole('button', { name: /Modifier/ })).toBeNull();
    expect(within(home).getByRole('switch', { name: 'Arrosage' })).toBeChecked();

    // A task of two places waits under each, saying both.
    for (const spot of ['Le Lac', 'Le Port']) {
      expect(region(spot).textContent).toContain('Quand j’arrive à Le Lac ou Le Port');
      expect(region(spot).textContent).toMatch(/Un spot de wing, rayon de 500\sm\./);
    }
    const gym = region('Salle de sport');
    expect(within(gym).getByRole('button', { name: `Modifier «${NNBSP}Salle de sport${NNBSP}»` })).toBeInTheDocument();
    expect(gym.textContent).toMatch(/Ajouté dans Lineup, rayon de 150\sm\./);
    expect(screen.getByRole('button', { name: 'Ajouter un lieu' })).toBeEnabled();
    expect(screen.queryByText('Lieu introuvable')).toBeNull();
  });

  it('never asks for the position history, says where it opens, and keeps its duration', async () => {
    const { calls } = open();
    await screen.findByRole('heading', { name: 'Maison' });
    expect(screen.getByTestId('positions').textContent).toContain('Mes positions');
    expect(screen.getByText('Elles s’ouvrent dans l’app Lineup sur iPhone ou Mac, derrière Face ID ou Touch ID.')).toBeInTheDocument();
    expect(await screen.findByRole('combobox', { name: 'Garder l’historique' })).toHaveValue('3');
    expect(calls.some((call) => call.path.startsWith('/hub/v1/location/history'))).toBe(false);
  });

  it('asks before keeping fewer days, and not before keeping more', async () => {
    const { calls } = open({
      'PUT /hub/v1/location/settings': (init) => ({ body: { ...fixtures.locationSettings, ...JSON.parse(String(init.body)) } }),
    });
    const picker = await screen.findByRole('combobox', { name: 'Garder l’historique' });
    await userEvent.selectOptions(picker, '1');
    const confirm = screen.getByRole('alertdialog', { name: `Effacer les positions plus anciennes${NNBSP}?` });
    expect(writes(calls)).toEqual([]);
    await userEvent.click(within(confirm).getByRole('button', { name: 'Réduire et effacer' }));
    await waitFor(() => expect(screen.getByRole('combobox', { name: 'Garder l’historique' })).toHaveValue('1'));
    await userEvent.selectOptions(screen.getByRole('combobox', { name: 'Garder l’historique' }), '30');
    await waitFor(() => expect(screen.getByRole('combobox', { name: 'Garder l’historique' })).toHaveValue('30'));
    expect(screen.queryByRole('alertdialog')).toBeNull();
    expect(writes(calls)).toEqual([
      ['PUT', '/hub/v1/location/settings', { history_days: 1 }],
      ['PUT', '/hub/v1/location/settings', { history_days: 30 }],
    ]);
  });

  it('turns a task off at once, and puts a switch back when the hub refuses it', async () => {
    const { calls } = open({
      'PUT /hub/v1/location/tasks/2026-11-24-arrosage/enabled': { body: { task: { ...task('2026-11-24-arrosage'), enabled: false } } },
      'PUT /hub/v1/location/tasks/departure/enabled': { status: 503, body: { detail: 'Could not save.', code: 'storage' } },
    });
    await screen.findByRole('heading', { name: 'Maison' });
    await userEvent.click(within(region('Maison')).getByRole('switch', { name: 'Arrosage' }));
    await waitFor(() => expect(within(region('Maison')).getByRole('switch', { name: 'Arrosage' })).not.toBeChecked());

    await userEvent.click(within(region('Maison')).getByRole('switch', { name: 'Vérifier la maison' }));
    await waitFor(() => expect(toastText()).toContain('Le hub n’a pas pu garder le changement.'));
    expect(within(region('Maison')).getByRole('switch', { name: 'Vérifier la maison' })).toBeChecked();
    expect(writes(calls)).toEqual([
      ['PUT', '/hub/v1/location/tasks/2026-11-24-arrosage/enabled', { enabled: false }],
      ['PUT', '/hub/v1/location/tasks/departure/enabled', { enabled: false }],
    ]);
  });

  it('adds a place where the first one is, with an idempotency key', async () => {
    let zones: LocationZone[] = clone(fixtures.locationZones.zones);
    const { calls } = open({
      'GET /hub/v1/location/zones': () => ({ body: { zones } }),
      'POST /hub/v1/location/zones': (init) => {
        const form = JSON.parse(String(init.body));
        const zone = { id: 'bureau', ...form, home: false, source: 'app', editable: true };
        zones = [...zones, zone];
        return { status: 201, body: { zone } };
      },
    });
    await userEvent.click(await screen.findByRole('button', { name: 'Ajouter un lieu' }));
    const dialog = screen.getByRole('dialog', { name: 'Nouveau lieu' });
    expect(within(dialog).getByRole('spinbutton', { name: 'Latitude' })).toHaveValue(48.8566);
    expect(within(dialog).getByRole('button', { name: 'Enregistrer' })).toBeDisabled();
    await userEvent.type(within(dialog).getByRole('textbox', { name: 'Nom' }), 'Bureau');
    await userEvent.click(within(dialog).getByRole('button', { name: 'Enregistrer' }));

    expect(await screen.findByRole('heading', { name: 'Bureau' })).toBeInTheDocument();
    expect(screen.queryByRole('dialog')).toBeNull();
    const post = calls.find((call) => call.method === 'POST')!;
    expect(post).toMatchObject({
      path: '/hub/v1/location/zones',
      body: { name: 'Bureau', latitude: 48.8566, longitude: 2.3522, radius_m: 200 },
    });
    expect(post.headers.get('Idempotency-Key')).toBeTruthy();
  });

  it('says why a place was refused, and keeps the form open', async () => {
    open({ 'POST /hub/v1/location/zones': { status: 409, body: { detail: 'Taken.', code: 'name_taken' } } });
    await userEvent.click(await screen.findByRole('button', { name: 'Ajouter un lieu' }));
    const dialog = screen.getByRole('dialog', { name: 'Nouveau lieu' });
    await userEvent.type(within(dialog).getByRole('textbox', { name: 'Nom' }), 'Maison');
    await userEvent.click(within(dialog).getByRole('button', { name: 'Enregistrer' }));
    expect(await within(dialog).findByRole('alert')).toHaveTextContent('Un lieu porte déjà ce nom.');
  });

  it('deletes a place of the app after a question', async () => {
    const { calls } = open({ 'DELETE /hub/v1/location/zones/salle-de-sport': { status: 204 } });
    await screen.findByRole('heading', { name: 'Salle de sport' });
    await userEvent.click(within(region('Salle de sport')).getByRole('button', { name: /Modifier/ }));
    const dialog = screen.getByRole('dialog', { name: 'Modifier le lieu' });
    expect(within(dialog).getByRole('textbox', { name: 'Nom' })).toHaveValue('Salle de sport');
    await userEvent.click(within(dialog).getByRole('button', { name: 'Supprimer le lieu' }));
    const confirm = screen.getByRole('alertdialog', { name: `Supprimer «${NNBSP}Salle de sport${NNBSP}»${NNBSP}?` });
    expect(confirm.textContent).toContain('Ses tâches sont supprimées avec lui.');
    await userEvent.click(within(confirm).getByRole('button', { name: 'Supprimer le lieu' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(writes(calls)).toEqual([['DELETE', '/hub/v1/location/zones/salle-de-sport', undefined]]);
  });

  it('runs a task now and says it started', async () => {
    const vent = task('2026-11-20-vent-au-lac');
    const { calls } = open({
      'POST /hub/v1/location/tasks/2026-11-20-vent-au-lac/run': { status: 202, body: { task: vent, started_at: '2026-11-26T14:35:00Z' } },
    });
    await screen.findByRole('heading', { name: 'Le Lac' });
    await userEvent.click(within(region('Le Lac')).getByRole('button', { name: /Vent au spot/ }));
    const dialog = screen.getByRole('dialog', { name: 'Modifier la tâche' });
    await userEvent.click(within(dialog).getByRole('button', { name: 'Lancer maintenant' }));
    expect(await within(dialog).findByText(/^Lancée\s: l’assistant répond dans le chat\.$/)).toBeInTheDocument();
    await userEvent.click(within(dialog).getByRole('button', { name: 'Annuler' }));
    expect(screen.getByTestId('started').textContent).toBe(`«${NNBSP}Vent au spot${NNBSP}» lancée${NNBSP}: l’assistant répond dans le chat.`);
    expect(writes(calls)).toEqual([['POST', '/hub/v1/location/tasks/2026-11-20-vent-au-lac/run', undefined]]);
  });

  it('saves a task with its revision and its places in the list’s order, until kept', async () => {
    const arrosage = task('2026-11-24-arrosage');
    const { calls } = open({
      'PUT /hub/v1/location/tasks/2026-11-24-arrosage': (init) => ({ body: { task: { ...arrosage, ...JSON.parse(String(init.body)) } } }),
    });
    await screen.findByRole('heading', { name: 'Maison' });
    await userEvent.click(within(region('Maison')).getByRole('button', { name: /Arrosage/ }));
    const dialog = screen.getByRole('dialog', { name: 'Modifier la tâche' });
    expect(within(dialog).getByRole('radio', { name: 'En partant' })).toBeChecked();
    await userEvent.click(within(dialog).getByRole('radio', { name: 'En arrivant' }));
    await userEvent.click(within(dialog).getByRole('button', { name: 'Tous les spots' }));
    expect(within(dialog).getByRole('button', { name: 'Tous les spots' })).toBeDisabled();
    await userEvent.click(within(dialog).getByRole('checkbox', { name: 'Maison' }));
    await userEvent.click(within(dialog).getByRole('switch', { name: 'Active' }));
    await userEvent.click(within(dialog).getByRole('button', { name: 'Enregistrer' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    const put = calls.find((call) => call.method === 'PUT')!;
    expect(put.path).toBe('/hub/v1/location/tasks/2026-11-24-arrosage');
    expect(put.headers.get('If-Match')).toBe('"9e3a51f0c7d2"');
    expect(put.body).toEqual({
      zone: 'le-lac',
      zones: ['le-lac', 'le-port'],
      kind: 'enter',
      title: 'Arrosage',
      request: 'Dis-moi si l\'arrosage du jardin est resté ouvert.',
      until: '2027-03-31',
      enabled: false,
    });
  });

  it('adds a task to a place, ready once it has a title and a request', async () => {
    const { calls } = open({
      'POST /hub/v1/location/tasks': (init) => ({ status: 201, body: { task: { id: 'new', ...JSON.parse(String(init.body)) } } }),
    });
    await screen.findByRole('heading', { name: 'Salle de sport' });
    await userEvent.click(within(region('Salle de sport')).getByRole('button', { name: 'Ajouter une tâche' }));
    const dialog = screen.getByRole('dialog', { name: 'Nouvelle tâche' });
    expect(within(dialog).getByRole('checkbox', { name: 'Salle de sport' })).toBeChecked();
    expect(within(dialog).queryByRole('button', { name: 'Lancer maintenant' })).toBeNull();
    const save = within(dialog).getByRole('button', { name: 'Enregistrer' });
    await userEvent.type(within(dialog).getByRole('textbox', { name: 'Titre' }), 'Séance');
    expect(save).toBeDisabled();
    await userEvent.type(within(dialog).getByRole('textbox', { name: 'Ce que fait l’assistant' }), 'Donne-moi ma séance du jour.');
    await userEvent.click(save);
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(writes(calls)).toEqual([
      [
        'POST',
        '/hub/v1/location/tasks',
        {
          zone: 'salle-de-sport',
          zones: ['salle-de-sport'],
          kind: 'enter',
          title: 'Séance',
          request: 'Donne-moi ma séance du jour.',
          enabled: true,
        },
      ],
    ]);
  });

  it('lists a task whose places are gone under its own section', async () => {
    const lost: ZoneTask = { ...task('2026-11-20-vent-au-lac'), id: 'old', title: 'Ancien spot', zone: null, zones: [], zone_names: ['Ancien spot'] };
    open({ 'GET /hub/v1/location/tasks': { body: { tasks: [...fixtures.locationTasks.tasks, lost] } } });
    expect(await screen.findByRole('heading', { name: 'Lieu introuvable' })).toBeInTheDocument();
    expect(region('Lieu introuvable').textContent).toContain('Ancien spot');
  });

  it('disables adding a place at 20', async () => {
    const zones = Array.from({ length: 20 }, (_, n) => ({ ...fixtures.locationZones.zones[3]!, id: `p${n}`, name: `Lieu ${n}` }));
    open({ 'GET /hub/v1/location/zones': { body: { zones } } });
    expect(await screen.findByRole('button', { name: 'Ajouter un lieu' })).toBeDisabled();
  });

  it('says what failed and tries again', async () => {
    let fail = true;
    open({
      'GET /hub/v1/location/zones': () => (fail ? { status: 500, body: { detail: 'Boom.', code: 'internal' } } : { body: fixtures.locationZones }),
    });
    const alert = await screen.findByRole('alert');
    fail = false;
    await userEvent.click(within(alert).getByRole('button', { name: 'Réessayer' }));
    expect(await screen.findByRole('heading', { name: 'Maison' })).toBeInTheDocument();
    expect(screen.queryByRole('alert')).toBeNull();
  });

  it('is in the sidebar and the palette while the hub offers location, and nowhere otherwise', async () => {
    const { router } = open({}, '/today');
    const sidebar = screen.getByRole('complementary', { name: 'Barre latérale' });
    expect(within(sidebar).getByRole('link', { name: /Lieux/ })).toHaveAttribute('href', '/lineup/places');
    await userEvent.keyboard('{Control>}k{/Control}');
    await userEvent.type(within(screen.getByRole('dialog', { name: 'Palette de commandes' })).getByRole('textbox'), 'lieux');
    await userEvent.click(screen.getByRole('option', { name: /Aller à Lieux/ }));
    expect(await screen.findByRole('heading', { level: 1, name: 'Lieux' })).toBeInTheDocument();
    expect(router.state.location.pathname).toBe('/lineup/places');
  });

  it('hides Lieux when the hub does not offer location', async () => {
    aboutStore.set({ assistant_name: 'Sam', languages: ['fr'], features: ['reminders', 'chat'] });
    const { calls } = open();
    expect(await screen.findByRole('heading', { name: /coupée sur ton hub/ })).toBeInTheDocument();
    const sidebar = screen.getByRole('complementary', { name: 'Barre latérale' });
    expect(within(sidebar).queryByRole('link', { name: /Lieux/ })).toBeNull();
    expect(calls.some((call) => call.path.startsWith('/hub/v1/location'))).toBe(false);
  });
});

describe('the kept days', () => {
  it('lists the menu’s durations with the hub’s own', () => {
    expect(keptChoices(3)).toEqual([0, 1, 3, 7, 14, 30, 90, 180, 365]);
    expect(keptChoices(366)).toEqual([0, 1, 3, 7, 14, 30, 90, 180, 365, 366]);
    expect(keptChoices(5)).toContain(5);
  });
});
