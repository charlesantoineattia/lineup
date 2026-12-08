import { screen, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { listOf } from '../../shared/i18n';
import { dataStrings, frenchLeft, inEnglish } from '../../test/english';
import { fixtures } from '../../test/fixtures';
import { mockFetch, renderApp, signIn, type MockRoutes } from '../../test/renderApp';

const NOW = new Date('2026-11-26T14:35:00Z');
const RECIPE = 'poulet-riz-brocoli';
const GUIDE = 'detartrer-la-machine-a-cafe';

beforeEach(() => {
  vi.useFakeTimers({ toFake: ['Date'] });
  vi.setSystemTime(NOW);
  inEnglish();
});

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

const bodies = [fixtures.guides, fixtures.guidesEmpty, fixtures.guideRecipe, fixtures.guideSteps];
const data = dataStrings(...bodies);
// The ask sheet starts from the recipe's first ingredients, lower-cased.
const lowered = fixtures.guideRecipe.guide.ingredients.map((ingredient) => ingredient.name.toLowerCase());

function open(path: string, routes: MockRoutes = {}) {
  signIn();
  mockFetch({
    'GET /hub/v1/overview': { body: fixtures.overview },
    'GET /hub/v1/guides': { body: fixtures.guides },
    [`GET /hub/v1/guides/${RECIPE}`]: { body: fixtures.guideRecipe },
    [`GET /hub/v1/guides/${GUIDE}`]: { body: fixtures.guideSteps },
    ...routes,
  });
  return renderApp(path);
}

const main = () => document.querySelector('main')!;
const recipeTitle = () => screen.findByRole('heading', { level: 1, name: 'Poulet, riz et brocoli' });

async function openMenuItem(name: string) {
  await userEvent.click(screen.getByRole('button', { name: 'More' }));
  await userEvent.click(screen.getByRole('menuitem', { name }));
}

describe('Recipes in English', () => {
  it('lists the recipes and the guides', async () => {
    const { router } = open('/recipes');
    expect(await screen.findByRole('heading', { level: 1, name: 'Recipes' })).toBeInTheDocument();
    const row = await screen.findByRole('link', { name: /Poulet, riz et brocoli/ });
    expect(row.textContent?.replace(/ /g, ' ')).toContain('5 steps·45 min');
    expect(screen.getByRole('button', { name: 'Ask Sam' })).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);

    await router.navigate('/guides');
    expect(await screen.findByRole('heading', { level: 1, name: 'Guides' })).toBeInTheDocument();
    await screen.findByRole('link', { name: /Détartrer la machine à café/ });
    expect(frenchLeft(main(), data)).toEqual([]);
  });

  it('says when there is nothing yet', async () => {
    open('/recipes', { 'GET /hub/v1/guides': { body: fixtures.guidesEmpty } });
    expect(await screen.findByText('Nothing here yet: ask Sam.')).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
  });

  it('shows a recipe and its menu', async () => {
    open(`/guide/${RECIPE}`);
    await recipeTitle();
    expect(screen.getByText('Recipe')).toBeInTheDocument();
    expect(screen.getByRole('region', { name: 'Ingredients' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Start step by step' })).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: 'More' }));
    expect(screen.getByRole('menuitem', { name: 'Add as a meal' })).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
    await userEvent.keyboard('{Escape}');

    // Scaled quantities are the hub's words with another number in front.
    await userEvent.click(screen.getByRole('button', { name: 'One serving more' }));
    expect(screen.getByText(/The recipe is written for 4 boîtes\./)).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Back to the recipe’s quantities' })).toBeInTheDocument();
  });

  it('shows a guide', async () => {
    open(`/guide/${GUIDE}`);
    expect(await screen.findByRole('heading', { level: 1, name: 'Détartrer la machine à café' })).toBeInTheDocument();
    expect(screen.getByRole('region', { name: 'Equipment' })).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
  });

  it('cooks step by step', async () => {
    open(`/guide/${RECIPE}`);
    await recipeTitle();
    await userEvent.click(screen.getByRole('button', { name: 'Start step by step' }));
    const stepper = await screen.findByRole('dialog', { name: 'Poulet, riz et brocoli' });
    expect(within(stepper).getByText('Step 1 of 5')).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
    await userEvent.click(within(stepper).getByRole('button', { name: /Next/ }));
    expect(within(stepper).getByRole('button', { name: 'Start the Riz timer, 11 min' })).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
  });

  it('opens the ask, meal and edit sheets', async () => {
    open(`/guide/${RECIPE}`);
    await recipeTitle();

    await openMenuItem('Ask Sam');
    const ask = await screen.findByRole('dialog', { name: 'Ask Sam' });
    expect(within(ask).getByRole('textbox', { name: 'Message to Sam' })).toHaveValue(
      `Suggest 3 recipes with ${listOf(lowered.slice(0, 5))}. Save them to my recipes.`,
    );
    expect(frenchLeft(main(), data, lowered)).toEqual([]);
    await userEvent.click(within(ask).getByRole('button', { name: 'Cancel' }));

    await openMenuItem('Add as a meal');
    const meal = await screen.findByRole('dialog', { name: 'Add as a meal' });
    expect(within(meal).getByRole('radio', { name: 'Snack' })).toBeChecked();
    expect(within(meal).getByText('1 serving')).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
    await userEvent.click(within(meal).getByRole('button', { name: 'Cancel' }));

    await openMenuItem('Edit');
    const edit = await screen.findByRole('dialog', { name: 'Edit the recipe' });
    expect(within(edit).getByRole('button', { name: 'Add an ingredient' })).toBeInTheDocument();
    expect(frenchLeft(main(), data)).toEqual([]);
  });
});
