/**
 * A recipe or a guide (DESIGN §7.7, native `RecipeOverviewView`): kicker, title, description,
 * chips, "Commencer pas à pas" (or "Reprendre"), its running timers, the checklist and the
 * steps, side by side in a wide pane. The quantities follow a number of servings of one's own
 * (web only).
 */

import type { ReactNode } from 'react';
import type { StepsGuide } from '../../api/guides';
import { guideImagePath } from '../../api/images';
import { HubImage } from '../../design/HubImage';
import { Icon } from '../../design/Icon';
import { Menu, type MenuItem } from '../../design/Menu';
import { number } from '../../shared/format';
import { localValue } from '../../shared/localValue';
import { clearCookingStep, cookingStore } from '../../shared/persoState';
import { useTimers } from '../../shared/timers';
import { recipesCopy as copy } from './copy';
import { baseServings, ingredientGroups, scaleQuantity, stepLabel } from './model';
import { TimerButton } from './TimerButton';
import { offers } from '../../shared/assistant';

function readChecked(raw: unknown): Record<string, number[]> | null {
  return raw && typeof raw === 'object' && !Array.isArray(raw) ? (raw as Record<string, number[]>) : null;
}

/** The ticked ingredients of each guide, kept on this device (native `ChecklistCard`). */
export const checklistStore = localValue<Record<string, number[]>>('lineup.checklist.v1', {}, readChecked);

export interface OverviewActions {
  start: (step: number | null) => void;
  addMeal: () => void;
  edit: () => void;
  askAssistant: () => void;
  delete: () => void;
}

export function RecipeOverview({
  guide,
  servings,
  onServings,
  actions,
  readOnly,
}: {
  guide: StepsGuide;
  /** The servings the quantities are shown for; null for the recipe's own. */
  servings: number | null;
  onServings: (servings: number | null) => void;
  actions: OverviewActions;
  readOnly: boolean;
}) {
  const saved = cookingStore.use()[guide.id];
  const savedIndex = saved && guide.steps.length > 0 ? Math.min(saved.index, guide.steps.length - 1) : null;
  const running = useTimers().filter((timer) => timer.guideId === guide.id);
  const isRecipe = guide.kind === 'recipe';
  const base = baseServings(guide.servings);
  const factor = base && servings !== null ? servings / base.count : 1;

  const menu: (MenuItem | 'divider')[] = [
    ...(isRecipe && offers('meals') ? [{ label: copy.action.addMeal, icon: 'meals' as const, onSelect: actions.addMeal, disabled: readOnly }] : []),
    { label: copy.action.edit, icon: 'pencil', onSelect: actions.edit, disabled: readOnly },
    ...(isRecipe && offers('requests') ? [{ label: copy.action.askAssistant, icon: 'sparkles' as const, onSelect: actions.askAssistant, disabled: readOnly }] : []),
    'divider',
    { label: copy.action.delete(guide.kind), icon: 'trash', onSelect: actions.delete, destructive: true, disabled: readOnly },
  ];

  return (
    <article className={`recipe recipe--${guide.kind}`} aria-labelledby="recipe-title">
      <header className="recipe__header">
        <div className="recipe__heading">
          <p className="t-kicker recipe__kicker">
            <Icon name={isRecipe ? 'recipes' : 'guides'} size={14} />
            {copy.kicker(guide.kind)}
          </p>
          <h1 className="t-large-title t-rounded" id="recipe-title">
            {guide.title}
          </h1>
        </div>
        <Menu label={copy.action.more} items={menu} />
      </header>
      {guide.description ? <p className="recipe__description t-secondary">{guide.description}</p> : null}
      <div className="recipe__chips">
        {guide.servings ? (
          <span className="chip recipe-chip">
            <Icon name="meals" size={12} />
            {guide.servings}
          </span>
        ) : null}
        {guide.duration_minutes > 0 ? (
          <span className="chip recipe-chip">
            <Icon name="timer" size={12} />
            {copy.duration(guide.duration_minutes)}
          </span>
        ) : null}
        <span className="chip recipe-chip">
          <Icon name="list" size={12} />
          {copy.steps(guide.steps.length)}
        </span>
      </div>

      {guide.steps.length > 0 ? (
        <div className="recipe__primary">
          <button type="button" className="button recipe__start" onClick={() => actions.start(savedIndex)}>
            <Icon name="play" size={16} />
            {savedIndex === null ? copy.start : copy.resume}
          </button>
          {savedIndex !== null ? (
            <>
              <p className="t-subheadline t-secondary">{copy.stepPosition(savedIndex + 1, guide.steps.length)}</p>
              <p className="recipe__secondary">
                <button
                  type="button"
                  className="button button--plain"
                  onClick={() => {
                    clearCookingStep(guide.id);
                    actions.start(0);
                  }}
                >
                  {copy.restart}
                </button>
                <button type="button" className="button button--plain" onClick={() => clearCookingStep(guide.id)}>
                  {copy.stopStepper}
                </button>
              </p>
            </>
          ) : null}
        </div>
      ) : null}

      {running.length > 0 ? (
        <section className="recipe-card" aria-labelledby="recipe-timers">
          <h2 className="t-headline" id="recipe-timers">
            {copy.timersTitle}
          </h2>
          <div className="recipe-timers">
            {running.map((timer) => {
              const step = Number(timer.key.split(':').pop());
              return (
                <TimerButton
                  key={timer.key}
                  guideId={guide.id}
                  guideTitle={guide.title}
                  step={Number.isFinite(step) ? step : 0}
                  seconds={timer.total}
                  label={timer.label}
                />
              );
            })}
          </div>
        </section>
      ) : null}

      <div className="recipe__columns">
        <ChecklistCard guide={guide} factor={factor}>
          {base && isRecipe ? <ServingsStepper base={base} servings={servings} onChange={onServings} /> : null}
        </ChecklistCard>
        <StepsCard guide={guide} current={savedIndex} />
      </div>
    </article>
  );
}

function ServingsStepper({
  base,
  servings,
  onChange,
}: {
  base: { count: number; rest: string };
  servings: number | null;
  onChange: (servings: number | null) => void;
}) {
  const value = servings ?? base.count;
  const set = (next: number) => onChange(next === base.count ? null : next);
  return (
    <div className="servings">
      <span className="servings__label t-subheadline">{copy.scale.label}</span>
      <span className="servings__control">
        <button type="button" className="button button--icon" aria-label={copy.scale.less} disabled={value <= 1} onClick={() => set(value - 1)}>
          <Icon name="minus" size={14} />
        </button>
        <output className="servings__value" aria-live="polite">
          {`${number(value)}${base.rest}`}
        </output>
        <button type="button" className="button button--icon" aria-label={copy.scale.more} disabled={value >= 50} onClick={() => set(value + 1)}>
          <Icon name="plus" size={14} />
        </button>
      </span>
      {servings !== null ? (
        <span className="servings__note t-caption t-secondary">
          {copy.scale.recipeMakes(`${number(base.count)}${base.rest}`)}{' '}
          <button type="button" className="button button--plain" onClick={() => onChange(null)}>
            {copy.scale.reset}
          </button>
        </span>
      ) : null}
    </div>
  );
}

/** The ingredients (or the equipment) by group, ticked on this device; "Tout décocher". */
export function ChecklistCard({ guide, factor = 1, children }: { guide: StepsGuide; factor?: number; children?: ReactNode }) {
  const all = checklistStore.use();
  const checked = new Set(all[guide.id] ?? []);
  const groups = ingredientGroups(guide.ingredients);
  const title = copy.checklistTitle(guide.kind);
  const toggle = (index: number) =>
    checklistStore.set((current) => {
      const mine = new Set(current[guide.id] ?? []);
      if (mine.has(index)) mine.delete(index);
      else mine.add(index);
      return { ...current, [guide.id]: [...mine].sort((a, b) => a - b) };
    });
  const uncheckAll = () =>
    checklistStore.set((current) => {
      const next = { ...current };
      delete next[guide.id];
      return next;
    });

  return (
    <section className="recipe-card checklist" aria-labelledby={`checklist-${guide.id}`}>
      <header className="recipe-card__header">
        <h2 className="t-headline" id={`checklist-${guide.id}`}>
          {title}
        </h2>
        {checked.size > 0 ? (
          <span className="recipe-card__end">
            <span className="t-caption t-secondary">{copy.checklist.count(checked.size, guide.ingredients.length)}</span>
            <button type="button" className="button button--plain" onClick={uncheckAll}>
              {copy.checklist.uncheckAll}
            </button>
          </span>
        ) : null}
      </header>
      {children}
      {guide.ingredients.length === 0 ? <p className="t-secondary">{copy.checklist.empty}</p> : null}
      {groups.map((group) => (
        <div key={group.name || '-'} className="checklist__group">
          {group.name ? <h3 className="t-section-header checklist__group-title">{group.name}</h3> : null}
          <ul className="checklist__items">
            {group.items.map(({ index, ingredient }) => {
              const on = checked.has(index);
              const quantity = scaleQuantity(ingredient.quantity, factor);
              return (
                <li key={index}>
                  <label className={`checklist__item${on ? ' is-checked' : ''}`}>
                    <input type="checkbox" className="checklist__box" checked={on} onChange={() => toggle(index)} />
                    <span className="checklist__name">{ingredient.name}</span>
                    {quantity ? <span className="checklist__quantity">{quantity}</span> : null}
                  </label>
                </li>
              );
            })}
          </ul>
        </div>
      ))}
    </section>
  );
}

function StepsCard({ guide, current }: { guide: StepsGuide; current: number | null }) {
  return (
    <section className="recipe-card steps" aria-labelledby={`steps-${guide.id}`}>
      <h2 className="t-headline" id={`steps-${guide.id}`}>
        {copy.stepsTitle}
      </h2>
      <ol className="steps__list">
        {guide.steps.map((step, index) => (
          <li key={index} className={`steps__item${current === index ? ' is-current' : ''}`} aria-current={current === index ? 'step' : undefined}>
            <span className="steps__badge" aria-hidden="true">
              {index + 1}
            </span>
            <div className="steps__body">
              {step.title ? <h3 className="steps__title">{step.title}</h3> : null}
              <p className="steps__text">{step.text}</p>
              {step.image ? <HubImage path={guideImagePath(step.image)} alt="" className="steps__image" /> : null}
              {step.timer > 0 ? (
                <TimerButton guideId={guide.id} guideTitle={guide.title} step={index} seconds={step.timer} label={stepLabel(step, index)} />
              ) : null}
            </div>
          </li>
        ))}
      </ol>
    </section>
  );
}
