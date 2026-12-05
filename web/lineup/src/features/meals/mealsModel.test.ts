import { describe, expect, it } from 'vitest';
import type { Advice, MealsResponse } from '../../api/meals';
import { clone, fixtures } from '../../test/fixtures';
import {
  addDays,
  adviceView,
  dayContent,
  dayTitle,
  estimateState,
  estimateStatus,
  gauge,
  isDayBusy,
  likelyMoment,
  parseFigure,
  sheetTitle,
} from './mealsModel';

const NBSP = ' ';

describe('the journal model', () => {
  it('names the days as the native app', () => {
    expect(dayTitle('2026-11-26', '2026-11-26')).toBe('Aujourd’hui');
    expect(dayTitle('2026-11-25', '2026-11-26')).toBe('Hier');
    expect(dayTitle('2026-11-24', '2026-11-26')).toBe('Mardi 24 novembre');
    expect(sheetTitle('2026-11-26', '2026-11-26', false)).toBe('Nouveau repas');
    expect(sheetTitle('2026-11-24', '2026-11-26', false)).toBe('Repas · mar. 24 nov.');
    expect(sheetTitle('2026-11-24', '2026-11-26', true)).toBe('Modifier le repas');
    expect(addDays('2026-10-25', 1)).toBe('2026-10-26');
    expect(addDays('2026-03-01', -1)).toBe('2026-02-28');
  });

  it('guesses the moment from the time', () => {
    expect(likelyMoment('04:59')).toBe('snack');
    expect(likelyMoment('05:00')).toBe('breakfast');
    expect(likelyMoment('10:30')).toBe('lunch');
    expect(likelyMoment('14:30')).toBe('snack');
    expect(likelyMoment('18:30')).toBe('dinner');
    expect(likelyMoment('22:30')).toBe('snack');
  });

  it('scales a gauge a quarter past the band', () => {
    expect(gauge(64.5, [100, 125])).toMatchObject({ state: 'under', bandFrom: 0.64, bandTo: 0.8 });
    expect(gauge(110, [100, 125]).state).toBe('within');
    expect(gauge(500, [100, 125])).toMatchObject({ state: 'over', fill: 1 });
  });

  it('says who estimated what', () => {
    const totals = fixtures.meals.totals;
    expect(estimateStatus(totals, 0)).toBe('Sam a estimé 2 repas sur 3.');
    expect(estimateStatus({ ...totals, estimated: 3 }, 0)).toBe('Estimé par Sam, 3 repas.');
    expect(estimateStatus({ ...totals, estimated: 0 }, 0)).toBe('Sam n’a encore rien estimé.');
    expect(estimateStatus(totals, 1)).toBe('Sam a estimé 1 repas sur 3, toi 1.');
    expect(estimateStatus({ ...totals, meals: 0 }, 0)).toBeNull();
  });

  it('reads the estimate state of each meal', () => {
    const day = fixtures.mealsEstimating;
    expect(day.meals.map((meal) => estimateState(meal, day.estimating))).toContain('estimating');
    expect(estimateState(fixtures.meals.meals[2]!, [])).toBe('unavailable');
    expect(estimateState(fixtures.meals.meals[0]!, [])).toBe('shown');
  });

  it('counts the totals again while a meal waits to be deleted, and builds the strip', () => {
    const day = clone(fixtures.meals);
    const content = dayContent(day, new Set([day.meals[1]!.id]));
    expect(content.totals).toMatchObject({ meals: 2, estimated: 1, protein_g: 27, kcal: 390 });
    expect(content.strip.map((d) => d.date)).toEqual([
      '2026-11-20',
      '2026-11-21',
      '2026-11-22',
      '2026-11-23',
      '2026-11-24',
      '2026-11-25',
      '2026-11-26',
    ]);
    expect(content.strip[6]).toMatchObject({ protein_g: 27, meals: 2 });
    expect(content.previous[0]!.date).toBe('2026-11-25');
    expect(content.daysWithMeals.has('2026-11-26')).toBe(true);
  });

  it('says what the advice card shows', () => {
    const advice: Advice = {
      balanced: true,
      headline: 'Journée équilibrée',
      summary: '',
      suggestions: [],
      at: '2026-11-26T13:20:00Z',
      fresh: true,
    };
    const day = (fields: Partial<MealsResponse>): MealsResponse => ({ ...clone(fixtures.meals), estimating: [], ...fields });

    const { advice: _advice, advising: _advising, ...older } = day({});
    expect(adviceView(older as MealsResponse, 3)).toEqual({ kind: 'hidden' });
    expect(adviceView(day({ advice: null, advising: false }), 0)).toEqual({ kind: 'hidden' });
    expect(adviceView(day({ advice: null, advising: false }), 3)).toEqual({ kind: 'ask' });
    expect(adviceView(day({ advice: null, advising: false, estimating: ['36246033f836'] }), 3)).toEqual({ kind: 'hidden' });
    expect(adviceView(day({ advice: null, advising: true }), 3)).toEqual({ kind: 'waiting' });
    expect(adviceView(day({ advice, advising: false }), 3)).toEqual({ kind: 'shown', advice, busy: false, stale: false });
    expect(adviceView(day({ advice: { ...advice, fresh: false }, advising: true }), 3)).toMatchObject({ busy: true, stale: true });
    expect(adviceView(day({ advice: { ...advice, fresh: false }, advising: false }), 3)).toMatchObject({ busy: false, stale: true });
    expect(
      adviceView(day({ advice: { ...advice, fresh: false }, advising: false, estimating: ['36246033f836'] }), 3),
    ).toMatchObject({ busy: true, stale: true });
    const partial = { balanced: false, headline: 'Peu de légumes', at: advice.at, fresh: true } as Advice;
    expect(adviceView(day({ advice: partial, advising: false }), 3)).toMatchObject({ advice: { summary: '', suggestions: [] } });
  });

  it('asks the day again while an estimate or an advice is under way', () => {
    const day = clone(fixtures.meals);
    expect(isDayBusy(undefined)).toBe(false);
    expect(isDayBusy({ ...day, estimating: [] })).toBe(false);
    expect(isDayBusy({ ...day, estimating: ['36246033f836'] })).toBe(true);
    expect(isDayBusy({ ...day, estimating: [], advising: true })).toBe(true);
    expect(isDayBusy({ ...day, estimating: [], advising: false })).toBe(false);
  });

  it('reads French figures', () => {
    expect(parseFigure('12,5')).toBe(12.5);
    expect(parseFigure(`2${NBSP}380`)).toBe(2380);
    expect(parseFigure('')).toBeNull();
    expect(parseFigure('abc')).toBeNaN();
  });
});
