/** The words of the assistant's tasks (the native `Tasks` table). */

import { assistantName, ofAssistant } from '../../shared/assistant';

const plural = (n: number, one: string, other: string) => (Math.abs(n) < 2 ? one : other);

export const tasksCopy = {
  get title() {
    return `Tâches ${ofAssistant()}`;
  },
  titleIn: (space: string) => `Tâches ${ofAssistant()} ${space}`,
  section: {
    today: 'Aujourd’hui',
    later: 'À venir',
    past: 'Faites',
  },
  count: (n: number) => `${n} ${plural(n, 'tâche', 'tâches')}`,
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
