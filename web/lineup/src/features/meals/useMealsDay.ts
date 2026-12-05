/**
 * One day of the journal and every write on it (the native `MealsStore`): create, edit, the
 * estimate asked again or corrected, and the delete that waits 5 s behind "Annuler". Each
 * write updates the day at once, then reloads it (the totals are the server's) and the
 * overview (Aujourd'hui's meals row).
 */

import { useQuery, useQueryClient, type QueryClient } from '@tanstack/react-query';
import { useCallback, useMemo } from 'react';
import type { HubResponse } from '../../api/client';
import { isHubError } from '../../api/errors';
import { hub } from '../../api/hub';
import {
  correctEstimate,
  createMeal,
  deleteMeal,
  mealsQuery,
  requestAdvice,
  requestEstimate,
  type AdviceAnswer,
  updateMeal,
  type EstimateForm,
  type Meal,
  type MealForm,
  type MealsResponse,
} from '../../api/meals';
import type { LocalDay } from '../../api/types';
import { useSession } from '../../auth/session';
import { commonCopy, errorMessage } from '../../shared/copy';
import { useOnline } from '../../shared/hooks';
import { useStaging } from '../../shared/staging';
import { useToast } from '../../shared/toast';
import { mealsCopy as copy } from './copy';
import { isDayBusy } from './mealsModel';

type Cached = HubResponse<MealsResponse>;

/** While an estimate or an advice is under way, the day is asked again this often. */
export const ESTIMATE_POLL_MS = 4000;

/** Puts the server's answer to `POST /meals/advice` in the day's cache. */
export function putAdvice(queryClient: QueryClient, day: LocalDay, answer: AdviceAnswer): void {
  queryClient.setQueryData<Cached>(['meals', day], (old) =>
    old ? { ...old, data: { ...old.data, advice: answer.advice, advising: answer.advising } } : old,
  );
}

/** Puts a meal in its day's cached list (`null` takes it out), with its estimating flag. */
export function putMeal(queryClient: QueryClient, day: LocalDay, id: string, next: Meal | null, estimating?: boolean): void {
  queryClient.setQueryData<Cached>(['meals', day], (old) => {
    if (!old) return old;
    const meals = old.data.meals.filter((meal) => meal.id !== id);
    let list = old.data.estimating.filter((other) => other !== id);
    if (next && estimating) list = [...list, next.id];
    if (next && estimating === undefined && old.data.estimating.includes(id)) list = [...list, next.id];
    return { ...old, data: { ...old.data, meals: next ? [...meals, next] : meals, estimating: list } };
  });
}

/** The day's own sentence for a failed write; the shared one for the rest. */
export function mealsErrorMessage(error: unknown): string {
  if (!isHubError(error)) return commonCopy.error.unknown;
  if (error.code === 'disabled') return copy.estimate.disabled;
  if (error.code === 'no_meals') return copy.advice.noMeals;
  return errorMessage(error);
}

export function useMealsDay(day: LocalDay) {
  const { session } = useSession();
  const queryClient = useQueryClient();
  const toast = useToast();
  const online = useOnline();
  const query = useQuery({
    ...mealsQuery(hub, day),
    enabled: session !== null,
    refetchInterval: (current) => (isDayBusy(current.state.data?.data) ? ESTIMATE_POLL_MS : false),
  });
  const staging = useStaging<'delete'>();

  const data = query.data?.data;
  const servedOffline = query.data?.offline ?? false;
  const readOnly = !online || servedOffline || isHubError(query.error, 'offline');
  const hidden = useMemo(() => new Set(staging.staged.keys()), [staging.staged]);

  const reload = useCallback(() => {
    void queryClient.invalidateQueries({ queryKey: ['meals'] });
    void queryClient.invalidateQueries({ queryKey: ['overview'] });
  }, [queryClient]);

  const failed = useCallback(
    (error: unknown, retry?: () => void) => {
      if (isHubError(error, 'not_found')) reload();
      toast.show({
        text: `${commonCopy.state.sendFailed} · ${mealsErrorMessage(error)}`,
        action: retry && !isHubError(error, 'not_found') ? { label: commonCopy.retry, onClick: retry } : undefined,
      });
    },
    [toast, reload],
  );

  const actions = useMemo(
    () => ({
      /** Throws, so the sheet can show a `422` under its field. */
      create: async (form: MealForm, key?: string) => {
        const { meal } = await createMeal(hub, form, key);
        putMeal(queryClient, meal.date, meal.id, meal, true);
        reload();
        return meal;
      },
      update: async (meal: Meal, form: MealForm) => {
        const answer = await updateMeal(hub, meal.id, form);
        const changed = form.text !== meal.text || form.photo !== undefined;
        putMeal(queryClient, meal.date, meal.id, answer.meal, changed ? true : undefined);
        reload();
        return answer.meal;
      },
      correct: async (meal: Meal, form: EstimateForm) => {
        const answer = await correctEstimate(hub, meal.id, form);
        putMeal(queryClient, meal.date, meal.id, answer.meal, false);
        reload();
        return answer.meal;
      },
      reestimate: async (meal: Meal) => {
        try {
          const answer = await requestEstimate(hub, meal.id);
          putMeal(queryClient, meal.date, meal.id, answer.meal, answer.estimating);
          reload();
        } catch (error) {
          failed(error, isHubError(error, 'disabled') ? undefined : () => void actions.reestimate(meal));
        }
      },
      advise: async () => {
        try {
          putAdvice(queryClient, day, await requestAdvice(hub, day));
          reload();
        } catch (error) {
          if (isHubError(error, 'no_meals')) reload();
          failed(error, isHubError(error, 'disabled') || isHubError(error, 'no_meals') ? undefined : () => void actions.advise());
        }
      },
      /** The card leaves at once; the DELETE goes once "Annuler" is gone. */
      delete: (meal: Meal) => {
        const send = async () => {
          try {
            await deleteMeal(hub, meal.id);
            putMeal(queryClient, meal.date, meal.id, null);
            staging.release(meal.id);
            reload();
          } catch (error) {
            staging.release(meal.id);
            failed(error, () => {
              staging.hold(meal.id, 'delete');
              void send();
            });
          }
        };
        staging.stage(meal.id, 'delete', () => void send());
        toast.show({ text: copy.toast.deleted, action: { label: copy.toast.undo, onClick: () => staging.undo(meal.id) } });
      },
      undoLast: () => staging.undoLast(),
    }),
    [day, queryClient, reload, failed, staging, toast],
  );

  return { query, data, hidden, readOnly, actions };
}
