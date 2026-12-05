import { describe, expect, it } from 'vitest';
import { clone, fixtures } from '../../test/fixtures';
import {
  draftForm,
  draftFrom,
  parseQuickAdd,
  parseRepeat,
  reminderOffer,
  ReminderText,
  repeatEvery,
  repeatText,
} from './remindersModel';

const NOW = new Date('2026-11-26T14:35:00Z'); // a Thursday, 15:35 in Paris
const NBSP = ' ';
const reminder = (id: string) => clone(fixtures.reminders.reminders.find((r) => r.id === id)!);

describe('reminder repetitions', () => {
  it('reads every form the API writes, and writes it back', () => {
    expect(parseRepeat('day')).toEqual({ kind: 'daily' });
    expect(parseRepeat('weekday')).toEqual({ kind: 'weekdays' });
    expect(parseRepeat('month')).toEqual({ kind: 'monthly' });
    expect(parseRepeat('3 days')).toEqual({ kind: 'everyDays', count: 3 });
    expect(parseRepeat('monday, thursday')).toEqual({ kind: 'weekly', days: [0, 3] });
    expect(parseRepeat('every full moon')).toEqual({ kind: 'unknown', raw: 'every full moon' });
    expect(repeatEvery(parseRepeat('thursday, monday'))).toBe('monday, thursday');
    expect(repeatEvery(parseRepeat('every full moon'))).toBe('every full moon');
  });

  it('says them in French', () => {
    expect(repeatText(parseRepeat('monday, thursday'))).toBe('chaque lundi et jeudi');
    expect(repeatText(parseRepeat('3 days'))).toBe(`tous les 3${NBSP}jours`);
    expect(repeatText(parseRepeat(null))).toBeNull();
  });
});

describe('reminder text', () => {
  const text = new ReminderText(NOW);

  it('names the days around today', () => {
    expect(text.day('2026-11-26')).toBe('aujourd’hui');
    expect(text.day('2026-11-27')).toBe('demain');
    expect(text.day('2026-11-25')).toBe('hier');
    expect(text.day('2026-11-28')).toBe('sam.');
    expect(text.day('2026-12-05')).toBe('5 déc.');
  });

  it('snoozes to tomorrow and next Monday at the reminder’s own time', () => {
    const comptable = reminder('2026-11-20-appeler-le-comptable');
    expect(text.tomorrow(comptable)).toEqual({ day: '2026-11-27', time: { hour: 9, minute: 0 } });
    expect(text.nextMonday(comptable)).toEqual({ day: '2026-11-30', time: { hour: 9, minute: 0 } });
  });

  it('offers what the native app offers', () => {
    expect(reminderOffer(reminder('2026-11-01-vitamines'), text)).toMatchObject({ complete: true, stop: true, snooze: true });
    expect(reminderOffer(reminder('2026-11-02-point-equipe'), text)).toMatchObject({ complete: false, stop: true });
    expect(reminderOffer(reminder('2026-11-18-dossier-banque'), text)).toMatchObject({ restore: true, delete: true, edit: false });
    expect(reminderOffer(reminder('2026-11-01-vitamines'), text, true)).toMatchObject({ complete: false, delete: false });
  });
});

describe('the reminder form', () => {
  it('sends back what it was opened on', () => {
    const vitamines = reminder('2026-11-01-vitamines');
    expect(draftForm(draftFrom(vitamines, '2026-11-26'))).toEqual({
      title: 'Prendre les vitamines',
      on: '2026-11-01',
      until: null,
      every: 'day',
      times: ['08:00', '20:00'],
      group: null,
      details: '',
      space: 'perso',
    });
    const plants = reminder('2026-11-03-arroser-les-plantes');
    expect(draftForm(draftFrom(plants, '2026-11-26')).every).toBe('monday, thursday');
  });
});

describe('quick add', () => {
  it('reads a title, then a day and a time', () => {
    expect(parseQuickAdd('appeler le comptable demain 9h', '2026-11-26')).toEqual({
      title: 'Appeler le comptable',
      moment: { day: '2026-11-27', time: { hour: 9, minute: 0 } },
    });
    expect(parseQuickAdd('sortir le chien lundi 18h30', '2026-11-26')?.moment).toEqual({
      day: '2026-11-30',
      time: { hour: 18, minute: 30 },
    });
    expect(parseQuickAdd('acheter du pain', '2026-11-26')?.moment).toEqual({ day: '2026-11-26', time: null });
    expect(parseQuickAdd('  ', '2026-11-26')).toBeNull();
  });
});
