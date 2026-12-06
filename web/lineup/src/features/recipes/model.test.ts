import { describe, expect, it } from 'vitest';
import { fixtures } from '../../test/fixtures';
import { durationText } from './copy';
import {
  addIngredients,
  askPrompt,
  baseServings,
  draftFrom,
  draftGuide,
  draftProblems,
  ingredientGroups,
  leadingNumber,
  likelyMoment,
  line,
  lineOfField,
  moveLine,
  scaleQuantity,
  startingIngredients,
} from './model';

const NNBSP = ' ';
const NBSP = ' ';

describe('quantities', () => {
  it('reads the number a quantity starts with', () => {
    expect(leadingNumber('800 g')).toEqual({ value: 800, rest: ' g' });
    expect(leadingNumber('1,5 kg')).toEqual({ value: 1.5, rest: ' kg' });
    expect(leadingNumber('1/2 citron')).toEqual({ value: 0.5, rest: ' citron' });
    expect(leadingNumber('1 1/2 c. à soupe')).toEqual({ value: 1.5, rest: ' c. à soupe' });
    expect(leadingNumber('½ botte')).toEqual({ value: 0.5, rest: ' botte' });
    expect(leadingNumber('une pincée')).toBeNull();
  });

  it('scales the leading number and leaves the rest as written', () => {
    expect(scaleQuantity('800 g', 1.5)).toBe(`1${NNBSP}200 g`);
    expect(scaleQuantity('320 g', 1.5)).toBe('480 g');
    expect(scaleQuantity('2 têtes', 1.5)).toBe('3 têtes');
    expect(scaleQuantity('1 c. à café', 0.75)).toBe('0,75 c. à café');
    expect(scaleQuantity('25 cl', 1.5)).toBe('38 cl');
    expect(scaleQuantity('sel', 2)).toBe('sel');
    expect(scaleQuantity('800 g', 1)).toBe('800 g');
  });

  it('knows the servings a recipe is written for', () => {
    expect(baseServings('4 boîtes')).toEqual({ count: 4, rest: ' boîtes' });
    expect(baseServings('pour la semaine')).toBeNull();
    expect(baseServings('')).toBeNull();
  });

  it('groups the ingredients, ungrouped first', () => {
    const groups = ingredientGroups(fixtures.guideRecipe.guide.ingredients);
    expect(groups.map((group) => group.name)).toEqual(['', 'Protéines', 'Féculents', 'Légumes']);
    expect(groups[0]!.items.map((item) => item.index)).toEqual([3, 4]);
  });
});

describe('times', () => {
  it('writes durations as the native app does', () => {
    expect(durationText(45)).toBe(`45${NBSP}s`);
    expect(durationText(300)).toBe(`5${NBSP}min`);
    expect(durationText(450)).toBe(`7${NBSP}min${NBSP}30`);
    expect(durationText(3600)).toBe(`1${NBSP}h`);
    expect(durationText(5400)).toBe(`1${NBSP}h${NBSP}30`);
  });

  it('picks the moment of a time', () => {
    expect(likelyMoment('08:00')).toBe('breakfast');
    expect(likelyMoment('12:40')).toBe('lunch');
    expect(likelyMoment('15:35')).toBe('snack');
    expect(likelyMoment('20:00')).toBe('dinner');
    expect(likelyMoment('23:00')).toBe('snack');
  });
});

describe('the message to Sam', () => {
  it('follows the options', () => {
    expect(askPrompt(['courgette', 'feta', 'citron'], 3, null, null)).toBe(
      `Propose-moi 3 recettes avec${NNBSP}: courgette, feta et citron. Enregistre-les dans mes recettes.`,
    );
    expect(askPrompt([], 1, 30, 2)).toBe('Propose-moi une recette. 30 minutes maximum. Pour 2 personnes. Enregistre-la dans mes recettes.');
  });

  it('adds two chips from "courgette, feta" and none twice', () => {
    expect(addIngredients(['feta'], 'courgette, feta ,  ')).toEqual(['feta', 'courgette']);
  });

  it('starts from the recipe’s first ingredients', () => {
    expect(startingIngredients(fixtures.guideRecipe.guide)).toEqual([
      'filets de poulet',
      'riz basmati',
      'brocoli',
      "huile d'olive",
      'paprika fumé',
    ]);
  });
});

describe('the editor’s draft', () => {
  const guide = fixtures.guideRecipe.guide;

  it('drops empty lines and names what is missing', () => {
    const draft = draftFrom(guide);
    draft.ingredients.push(line({ name: '', quantity: '', group: '' }));
    draft.steps.push(line({ title: '', text: '', timer: 0, timer_label: '', image: '' }));
    expect(draftGuide(guide, draft).ingredients).toHaveLength(5);
    expect(draftGuide(guide, draft).steps).toHaveLength(5);
    expect(draftProblems(draft)).toEqual([]);
    draft.title = ' ';
    draft.ingredients[0]!.value.name = '';
    expect(draftProblems(draft).map((p) => p.kind)).toEqual(['title', 'ingredient']);
  });

  it('moves a line and finds the line of a server field', () => {
    const draft = draftFrom(guide);
    const first = draft.steps[0]!.id;
    draft.steps = moveLine(draft.steps, first, 1);
    expect(draft.steps[1]!.id).toBe(first);
    expect(moveLine(draft.steps, draft.steps[0]!.id, -1)).toBe(draft.steps);
    expect(lineOfField(draft, 'steps[1].timer')).toEqual({ list: 'steps', id: first });
    expect(lineOfField(draft, 'title')).toBeNull();
  });
});
