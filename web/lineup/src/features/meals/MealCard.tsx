/** One meal (DESIGN §7.10): the photo at 16:10, the moment and time, the text, then the assistant's estimate. */

import { Link } from 'react-router';
import { mealPhotoPath } from '../../api/images';
import type { Estimate, Meal } from '../../api/meals';
import { paths } from '../../app/links';
import { HubImage } from '../../design/HubImage';
import { Icon } from '../../design/Icon';
import { Menu, type MenuItem } from '../../design/Menu';
import { number } from '../../shared/format';
import { mealsCopy as copy } from './copy';
import { momentIcon, momentLabel, portions, type EstimateState } from './mealsModel';

export interface MealCardActions {
  openPhoto: () => void;
  edit: () => void;
  correct: () => void;
  reestimate: () => void;
  delete: () => void;
}

export function MealCard({
  meal,
  estimate,
  readOnly,
  actions,
}: {
  meal: Meal;
  estimate: EstimateState;
  readOnly: boolean;
  actions: MealCardActions;
}) {
  const photo = mealPhotoPath(meal.photo);
  const items: (MenuItem | 'divider')[] = [
    { label: copy.action.edit, icon: 'pencil', onSelect: actions.edit, disabled: readOnly },
    { label: copy.action.correct, icon: 'sparkles', onSelect: actions.correct, disabled: readOnly },
    { label: copy.action.reestimate, icon: 'refresh', onSelect: actions.reestimate, disabled: readOnly || estimate === 'estimating' },
    ...(photo ? [{ label: copy.action.openPhoto, icon: 'photo' as const, onSelect: actions.openPhoto }] : []),
    'divider',
    { label: copy.action.delete, icon: 'trash', onSelect: actions.delete, destructive: true, disabled: readOnly },
  ];
  return (
    <article
      className="meal-card"
      data-row-id={meal.id}
      data-list-row
      tabIndex={0}
      aria-label={`${momentLabel(meal.moment)} · ${meal.time}${meal.text ? ` · ${meal.text}` : ''}`}
    >
      {photo ? (
        <button type="button" className="meal-card__photo" onClick={actions.openPhoto} aria-label={copy.card.photo} title={copy.card.photoHint}>
          <HubImage path={photo} alt="" />
        </button>
      ) : null}
      <div className="meal-card__body">
        <div className="meal-card__head">
          <span className="chip meal-moment">
            <Icon name={momentIcon(meal.moment)} size={12} />
            {momentLabel(meal.moment)}
          </span>
          <span className="t-caption t-secondary meal-card__time">{meal.time}</span>
          <span className="meal-card__menu">
            <Menu label={copy.action.actions} items={items} />
          </span>
        </div>
        {meal.text ? <p className="meal-card__text">{meal.text}</p> : null}
        {meal.recipe ? (
          <Link className="meal-card__recipe t-footnote" to={paths.guide(meal.recipe.id)} aria-label={copy.card.recipeOpen(meal.recipe.title)}>
            <Icon name="recipes" size={13} />
            {copy.card.recipe(portions(meal.recipe.portions), meal.recipe.portions)}
          </Link>
        ) : null}
        <EstimateBlock state={estimate} estimate={meal.estimate} retry={readOnly ? undefined : actions.reestimate} />
      </div>
    </article>
  );
}

function EstimateBlock({ state, estimate, retry }: { state: EstimateState; estimate: Estimate | null; retry?: () => void }) {
  if (state === 'estimating') {
    return (
      <div className="meal-estimate" aria-busy="true">
        <span className="meal-estimate__title">
          <span className="meal-spinner" aria-hidden="true" />
          {copy.estimate.running}
        </span>
        <span className="meal-estimate__figures meal-estimate__figures--placeholder" aria-hidden="true">
          <span className="skeleton skeleton--line" style={{ width: '40%' }} />
        </span>
      </div>
    );
  }
  if (state === 'unavailable' || !estimate) {
    return (
      <div className="meal-estimate meal-estimate--quiet">
        <span className="meal-estimate__title t-secondary">
          <Icon name="sparkles" size={13} />
          {copy.estimate.unavailable}
        </span>
        {retry ? (
          <button type="button" className="button button--plain meal-estimate__retry" onClick={retry}>
            {copy.estimate.retry}
          </button>
        ) : null}
      </div>
    );
  }
  const macros = [
    estimate.fat_g !== null && estimate.fat_g !== undefined ? copy.totals.fat(number(estimate.fat_g)) : null,
    estimate.carbs_g !== null && estimate.carbs_g !== undefined ? copy.totals.carbs(number(estimate.carbs_g)) : null,
  ].filter((part): part is string => part !== null);
  return (
    <div className="meal-estimate">
      <span className="meal-estimate__title">
        <Icon name={estimate.by === 'user' ? 'pencil' : 'sparkles'} size={13} />
        {estimate.by === 'user' ? copy.estimate.byUser : copy.estimate.title}
      </span>
      <span className="meal-estimate__figures">
        <span className="meal-metric">
          <span className="meal-metric__value t-rounded">{number(estimate.protein_g)}</span>
          <span className="t-footnote t-secondary">{copy.unit.proteinShort}</span>
        </span>
        <span className="meal-metric">
          <span className="meal-metric__value t-rounded">{number(estimate.kcal)}</span>
          <span className="t-footnote t-secondary">{copy.unit.kcalShort}</span>
        </span>
      </span>
      {macros.length > 0 ? <span className="t-footnote t-secondary meal-estimate__macros">{macros.join(' · ')}</span> : null}
      {estimate.comment ? <span className="t-footnote t-secondary">{estimate.comment}</span> : null}
      {estimate.failed ? (
        <span className="meal-estimate__failed t-footnote t-secondary">
          {copy.estimate.failedKept}
          {retry ? (
            <button type="button" className="button button--plain meal-estimate__retry" onClick={retry}>
              {copy.estimate.retry}
            </button>
          ) : null}
        </span>
      ) : null}
    </div>
  );
}
