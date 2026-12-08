/** The words of the assistant's tasks (the native `Tasks` table). */

import { assistantName, assistantPossessive, ofAssistant } from '../../shared/assistant';
import { localized, pluralEn, pluralFr } from '../../shared/i18n';

const fr = {
  get title() {
    return `Tâches ${ofAssistant()}`;
  },
  titleIn: (space: string) => `Tâches ${ofAssistant()} ${space}`,
  section: {
    today: 'Aujourd’hui',
    later: 'À venir',
    past: 'Faites',
  },
  count: (n: number) => `${n} ${pluralFr(n, 'tâche', 'tâches')}`,
  action: {
    skip: 'Passer aujourd’hui',
    cancel: 'Annuler la tâche',
    cancelShort: 'Annuler',
    movePro: 'Déplacer vers Pro',
    movePerso: 'Déplacer vers Perso',
  },
  toast: {
    skipped: 'Passée pour aujourd’hui',
    canceled: 'Tâche annulée',
    moved: (space: string) => `Tâche déplacée vers ${space}`,
    undo: 'Annuler',
  },
  empty: 'Aucune tâche prévue.',
  get emptyDetail() {
    return `Demande à ${assistantName()} de s’en charger : la tâche s’écrit ici.`;
  },
  footer: {
    get askAssistant() {
      return `Les tâches s’écrivent en les demandant à ${assistantName()}.`;
    },
    synced: (age: string) => `Synchronisé · ${age}`,
  },
  bannerStale: (age: string) => `Les tâches ne sont plus actualisées. Dernière synchronisation : ${age}.`,
  row: {
    canceled: (when: string) => `annulée ${when}`,
    closed: (when: string) => `terminée ${when}`,
    digest: (n: number) => `digest de ${n}`,
    folded: (digest: string) => `dans « ${digest} »`,
    next: (when: string) => `prochaine : ${when}`,
    overdue: (when: string) => `prévue ${when}`,
    skippedToday: 'passée aujourd’hui',
    until: (day: string) => `jusqu’au ${day}`,
    pending: 'En attente d’envoi',
  },
  unfold: {
    once: (when: string) => `Une seule fois, ${when}`,
    since: (day: string) => `Depuis le ${day}`,
    show: 'Afficher le détail',
  },
};

const en: typeof fr = {
  get title() {
    return `${assistantPossessive()} tasks`;
  },
  titleIn: (space: string) => `${assistantPossessive()} ${space} tasks`,
  section: {
    today: 'Today',
    later: 'Upcoming',
    past: 'Done',
  },
  count: (n: number) => `${n} ${pluralEn(n, 'task', 'tasks')}`,
  action: {
    skip: 'Skip today',
    cancel: 'Cancel task',
    cancelShort: 'Cancel',
    movePro: 'Move to Pro',
    movePerso: 'Move to Perso',
  },
  toast: {
    skipped: 'Skipped for today',
    canceled: 'Task cancelled',
    moved: (space: string) => `Task moved to ${space}`,
    undo: 'Undo',
  },
  empty: 'No tasks planned.',
  get emptyDetail() {
    return `Ask ${assistantName()} to take care of it: the task is written here.`;
  },
  footer: {
    get askAssistant() {
      return `Tasks are written by asking ${assistantName()}.`;
    },
    synced: (age: string) => `Synced · ${age}`,
  },
  bannerStale: (age: string) => `Tasks are no longer refreshed. Last sync: ${age}.`,
  row: {
    canceled: (when: string) => `cancelled ${when}`,
    closed: (when: string) => `done ${when}`,
    digest: (n: number) => `digest of ${n}`,
    folded: (digest: string) => `in “${digest}”`,
    next: (when: string) => `next: ${when}`,
    overdue: (when: string) => `planned ${when}`,
    skippedToday: 'skipped today',
    until: (day: string) => `until ${day}`,
    pending: 'Waiting to be sent',
  },
  unfold: {
    once: (when: string) => `Once, ${when}`,
    since: (day: string) => `Since ${day}`,
    show: 'Show details',
  },
};

export const tasksCopy = localized({ fr, en });
