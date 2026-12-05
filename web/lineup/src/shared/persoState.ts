/**
 * What the Perso features keep on this device and the Perso hero of Aujourd'hui reads
 * (DESIGN §7.1, §7.3, §7.7): the workout run in progress and the cooking step of each guide.
 */

import { localValue } from './localValue';

/** A run is resumable for 6 h after its last step (DESIGN §7.3). */
export const RUN_RESUMABLE_MS = 6 * 3_600_000;

export interface SavedRun {
  guideId: string;
  /** The session's index in the programme (`/workout/<guide>/<session>`). */
  session: number;
  sessionName: string;
  guideTitle: string;
  /** The step shown, 0-based, and the number of steps of the timeline. */
  index: number;
  total: number;
  /** Epoch ms. */
  startedAt: number;
  updated: number;
  /** The runner's own state (done steps, efforts…), read back by the runner only. */
  state: unknown;
}

function readRun(raw: unknown): SavedRun | null {
  if (!raw || typeof raw !== 'object') return null;
  const run = raw as Partial<SavedRun>;
  if (typeof run.guideId !== 'string' || typeof run.session !== 'number' || typeof run.updated !== 'number') return null;
  return run as SavedRun;
}

export const savedRunStore = localValue<SavedRun | null>('lineup.run.v1', null, readRun);

/** The saved run, when it is still resumable at `now`. */
export function resumableRun(run: SavedRun | null, now: number = Date.now()): SavedRun | null {
  return run && now - run.updated < RUN_RESUMABLE_MS ? run : null;
}

export interface CookingStep {
  /** 0-based. */
  index: number;
  total: number;
  title: string;
  kind: 'recipe' | 'guide';
  updated: number;
}

function readCooking(raw: unknown): Record<string, CookingStep> | null {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  return raw as Record<string, CookingStep>;
}

/** The cooking stepper's step, per guide id. */
export const cookingStore = localValue<Record<string, CookingStep>>('lineup.cooking.v1', {}, readCooking);

export function saveCookingStep(guideId: string, step: CookingStep): void {
  cookingStore.set((all) => ({ ...all, [guideId]: step }));
}

export function clearCookingStep(guideId: string): void {
  cookingStore.set((all) => {
    const next = { ...all };
    delete next[guideId];
    return next;
  });
}

/** The latest saved cooking step of every guide, with its guide id. */
export function latestCookingStep(all: Record<string, CookingStep>): (CookingStep & { guideId: string }) | null {
  let latest: (CookingStep & { guideId: string }) | null = null;
  for (const [guideId, step] of Object.entries(all)) {
    if (!latest || step.updated > latest.updated) latest = { ...step, guideId };
  }
  return latest;
}
