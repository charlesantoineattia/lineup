/**
 * What Recettes and Guides compute: quantities for another number of servings, the message to
 * The assistant, the meal moment of a time, and the editor's draft (the native `RecipeDraft`).
 */

import type { Ingredient, Step, StepsGuide } from '../../api/guides';
import type { MealMoment } from '../../api/meals';
import { number } from '../../shared/format';
import { language, listOf } from '../../shared/i18n';
import { recipesCopy as copy } from './copy';

// --- Quantities ------------------------------------------------------------------------------

const VULGAR: Record<string, number> = { '¼': 0.25, '½': 0.5, '¾': 0.75, '⅓': 1 / 3, '⅔': 2 / 3, '⅛': 0.125 };

/**
 * The number a quantity starts with and the rest: "800 g" → 800 + " g", "1,5 kg", "1/2 citron",
 * "1 1/2 c. à soupe", "½ botte". Null when it does not start with a number ("une pincée").
 */
export function leadingNumber(text: string): { value: number; rest: string } | null {
  const source = text.trim();
  const mixed = /^(\d+)\s+(\d+)\s*\/\s*(\d+)/.exec(source);
  if (mixed && Number(mixed[3]) > 0) {
    return { value: Number(mixed[1]) + Number(mixed[2]) / Number(mixed[3]), rest: source.slice(mixed[0].length) };
  }
  const fraction = /^(\d+)\s*\/\s*(\d+)/.exec(source);
  if (fraction && Number(fraction[2]) > 0) {
    return { value: Number(fraction[1]) / Number(fraction[2]), rest: source.slice(fraction[0].length) };
  }
  const withVulgar = /^(\d+)?\s*([¼½¾⅓⅔⅛])/.exec(source);
  if (withVulgar) {
    return { value: Number(withVulgar[1] ?? 0) + VULGAR[withVulgar[2]!]!, rest: source.slice(withVulgar[0].length) };
  }
  const decimal = /^(\d+(?:[.,]\d+)?)/.exec(source);
  if (decimal) return { value: Number(decimal[1]!.replace(',', '.')), rest: source.slice(decimal[0].length) };
  return null;
}

/** A scaled amount, rounded as a cook reads it: 1 135 g → 1 135, 37,5 → 38, 0,375 → 0,38. */
function rounded(value: number): string {
  if (value >= 100) return number(Math.round(value / 5) * 5);
  if (value >= 10) return number(Math.round(value));
  return number(value, 2);
}

/** A quantity for `factor` times the recipe; one that does not start with a number stays as written. */
export function scaleQuantity(quantity: string, factor: number): string {
  if (factor === 1) return quantity;
  const parsed = leadingNumber(quantity);
  if (!parsed || parsed.value === 0) return quantity;
  return `${rounded(parsed.value * factor)}${parsed.rest}`;
}

/** The servings a recipe is written for, when they start with a number ("4 boîtes" → 4). */
export function baseServings(servings: string): { count: number; rest: string } | null {
  const parsed = leadingNumber(servings);
  if (!parsed || parsed.value <= 0 || !Number.isInteger(parsed.value)) return null;
  return { count: parsed.value, rest: parsed.rest };
}

// --- Groups --------------------------------------------------------------------------------

export interface IngredientGroup {
  name: string;
  items: { index: number; ingredient: Ingredient }[];
}

/** Ingredients by their group, in the order groups first appear; the ungrouped ones first. */
export function ingredientGroups(ingredients: Ingredient[]): IngredientGroup[] {
  const groups: IngredientGroup[] = [];
  const ungrouped: IngredientGroup = { name: '', items: [] };
  ingredients.forEach((ingredient, index) => {
    const name = ingredient.group.trim();
    if (!name) {
      ungrouped.items.push({ index, ingredient });
      return;
    }
    let group = groups.find((g) => g.name === name);
    if (!group) {
      group = { name, items: [] };
      groups.push(group);
    }
    group.items.push({ index, ingredient });
  });
  return ungrouped.items.length > 0 ? [ungrouped, ...groups] : groups;
}

/** A step's timer name: its own label, else its title, else "Étape N" (HubCore `KitchenTimer.stepLabel`). */
export function stepLabel(step: Step, index: number): string {
  return step.timer_label.trim() || step.title.trim() || copy.timer.stepLabel(index + 1);
}

export function stepTimerKey(guideId: string, index: number): string {
  return `${guideId}:${index}`;
}

// --- Meals ---------------------------------------------------------------------------------

export const MOMENTS: MealMoment[] = ['breakfast', 'lunch', 'snack', 'aperitif', 'dinner'];

/** The meal a time most likely is (HubCore `Moment.likely`). */
export function likelyMoment(time: string): MealMoment {
  const [h, m] = time.split(':').map(Number);
  const minutes = (h ?? 0) * 60 + (m ?? 0);
  if (minutes >= 5 * 60 && minutes < 10 * 60 + 30) return 'breakfast';
  if (minutes >= 10 * 60 + 30 && minutes < 14 * 60 + 30) return 'lunch';
  if (minutes >= 18 * 60 + 30 && minutes < 22 * 60 + 30) return 'dinner';
  return 'snack';
}

const pad = (n: number) => String(n).padStart(2, '0');

export function localDay(date: Date): string {
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
}

export function localTime(date: Date): string {
  return `${pad(date.getHours())}:${pad(date.getMinutes())}`;
}

export function timeZone(): string | undefined {
  try {
    return Intl.DateTimeFormat().resolvedOptions().timeZone || undefined;
  } catch {
    return undefined;
  }
}

// --- the assistant ----------------------------------------------------------------------------------

export const ASK_COUNTS = { min: 1, max: 5 };
export const ASK_TIMES = [15, 30, 45, 60, 90];
export const ASK_PEOPLE = [1, 2, 3, 4, 5, 6, 7, 8];
export const ASK_INGREDIENT_LIMIT = 12;
export const ASK_TEXT_LIMIT = 2000;

function andList(items: string[]): string {
  try {
    return listOf(items);
  } catch {
    return items.length < 2 ? (items[0] ?? '') : `${items.slice(0, -1).join(', ')}${copy.ask.prompt.and}${items[items.length - 1]}`;
  }
}

/** The message the options write until the person changes it (native `RecipesCopy.prompt`). */
export function askPrompt(ingredients: string[], count: number, maxMinutes: number | null, servings: number | null): string {
  const words = copy.ask.prompt;
  const list = andList(ingredients);
  const parts: string[] = [];
  if (ingredients.length === 0) parts.push(count === 1 ? words.oneFree : words.manyFree(count));
  else parts.push(count === 1 ? words.one(list) : words.many(count, list));
  if (maxMinutes !== null) parts.push(words.time(maxMinutes));
  if (servings !== null) parts.push(words.servings(servings));
  parts.push(count === 1 ? words.saveOne : words.saveMany);
  return parts.join(' ');
}

/** "courgette, feta" adds two chips; what is there already, or past the limit, is left out. */
export function addIngredients(current: string[], typed: string): string[] {
  const next = [...current];
  for (const name of typed.split(',').map((part) => part.trim()).filter(Boolean)) {
    if (!next.includes(name) && next.length < ASK_INGREDIENT_LIMIT) next.push(name);
  }
  return next;
}

/** The first ingredients of the recipe the sheet was opened from, lower-cased, without repeats. */
export function startingIngredients(guide: StepsGuide | null | undefined): string[] {
  if (!guide) return [];
  const seen = new Set<string>();
  const names: string[] = [];
  for (const { name } of guide.ingredients) {
    const lower = name.trim().toLocaleLowerCase(language());
    if (lower && !seen.has(lower)) {
      seen.add(lower);
      names.push(lower);
    }
  }
  return names.slice(0, 5);
}

// --- The editor's draft --------------------------------------------------------------------

export const LIMITS = {
  title: 120,
  description: 2000,
  servings: 60,
  name: 200,
  quantity: 60,
  group: 80,
  stepTitle: 120,
  stepText: 2000,
  timerLabel: 60,
  lines: 100,
  durationMax: 1440,
};

export interface Line<V> {
  id: string;
  value: V;
}

export interface RecipeDraft {
  title: string;
  description: string;
  servings: string;
  durationMinutes: number;
  ingredients: Line<Ingredient>[];
  steps: Line<Step>[];
}

let lineCounter = 0;
export function line<V>(value: V): Line<V> {
  lineCounter += 1;
  return { id: `line-${lineCounter}`, value };
}

export function draftFrom(guide: StepsGuide): RecipeDraft {
  return {
    title: guide.title,
    description: guide.description,
    servings: guide.servings,
    durationMinutes: guide.duration_minutes,
    ingredients: guide.ingredients.map((ingredient) => line({ ...ingredient })),
    steps: guide.steps.map((step) => line({ ...step })),
  };
}

const blankIngredient = (item: Ingredient) => !item.name.trim() && !item.quantity.trim();
const blankStep = (step: Step) => !step.text.trim() && !step.title.trim() && step.timer === 0;

export function keptIngredients(draft: RecipeDraft): Line<Ingredient>[] {
  return draft.ingredients.filter((item) => !blankIngredient(item.value));
}

export function keptSteps(draft: RecipeDraft): Line<Step>[] {
  return draft.steps.filter((item) => !blankStep(item.value));
}

export type DraftProblem = { kind: 'title' } | { kind: 'noStep' } | { kind: 'step'; id: string } | { kind: 'ingredient'; id: string };

export function draftProblems(draft: RecipeDraft): DraftProblem[] {
  const found: DraftProblem[] = [];
  if (!draft.title.trim()) found.push({ kind: 'title' });
  const steps = keptSteps(draft);
  if (steps.length === 0) found.push({ kind: 'noStep' });
  for (const item of steps) if (!item.value.text.trim()) found.push({ kind: 'step', id: item.id });
  for (const item of keptIngredients(draft)) if (!item.value.name.trim()) found.push({ kind: 'ingredient', id: item.id });
  return found;
}

/** `PUT /guides/{id}`'s body: the guide with the draft's fields, empty lines dropped. */
export function draftGuide(guide: StepsGuide, draft: RecipeDraft): StepsGuide {
  return {
    id: guide.id,
    kind: guide.kind,
    title: draft.title.trim(),
    description: draft.description.trim(),
    servings: draft.servings.trim(),
    duration_minutes: draft.durationMinutes,
    ingredients: keptIngredients(draft).map(({ value }) => ({
      name: value.name.trim(),
      quantity: value.quantity.trim(),
      group: value.group.trim(),
    })),
    steps: keptSteps(draft).map(({ value }) => ({
      title: value.title.trim(),
      text: value.text.trim(),
      timer: value.timer,
      timer_label: value.timer > 0 ? value.timer_label.trim() : '',
      image: value.image,
    })),
    created_at: guide.created_at,
    updated_at: guide.updated_at,
    space: guide.space,
  };
}

export function sameEdit(guide: StepsGuide, draft: RecipeDraft): boolean {
  const a = draftGuide(guide, draft);
  const b = draftGuide(guide, draftFrom(guide));
  return JSON.stringify(a) === JSON.stringify(b);
}

/** `offset` -1 moves a line up, +1 down; nothing past either end. */
export function moveLine<V>(lines: Line<V>[], id: string, offset: number): Line<V>[] {
  const index = lines.findIndex((item) => item.id === id);
  const target = index + offset;
  if (index < 0 || target < 0 || target >= lines.length) return lines;
  const next = [...lines];
  [next[index], next[target]] = [next[target]!, next[index]!];
  return next;
}

/**
 * The line a server's `422` field names (`steps[2].timer`, `ingredients[0].name`): the index
 * counts the lines sent, so the empty ones dropped are skipped.
 */
export function lineOfField(draft: RecipeDraft, field: string | undefined): { list: 'steps' | 'ingredients'; id: string } | null {
  const match = /^(steps|ingredients)\[(\d+)\]/.exec(field ?? '');
  if (!match) return null;
  const list = match[1] as 'steps' | 'ingredients';
  const kept = list === 'steps' ? keptSteps(draft) : keptIngredients(draft);
  const item = kept[Number(match[2])];
  return item ? { list, id: item.id } : null;
}
