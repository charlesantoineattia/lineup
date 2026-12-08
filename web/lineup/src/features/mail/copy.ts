/** The words of the Mails screen (the native `Mails` table). The rule sentences are the hub's. */

import { assistantName } from '../../shared/assistant';
import { localized, pluralEn, pluralFr } from '../../shared/i18n';

/** The narrow no-break space before a French colon. */
const NNBSP = ' ';

const fr = {
  title: 'Mails',
  get subtitle() {
    return `Ce que ${assistantName()} fait seul sur tes mails.`;
  },
  paused: `Les accords permanents sont en pause${NNBSP}: aucune règle ne s’applique pour l’instant.`,
  openApprovals: 'Autorisations',
  off: 'Les automatismes des mails sont coupés sur ton hub.',
  loading: 'Chargement…',
  offers: {
    title: 'Propositions',
    footer: 'Une règle d’expéditeur ne range que ses mails, et seulement là où un accord permanent s’applique.',
    always: 'Toujours',
    never: 'Non',
    accepted: 'Règle créée',
    declined: 'Ne sera plus proposé',
  },
  rules: {
    title: 'Règles',
    empty: 'Aucune règle pour l’instant.',
    get emptyDetail() {
      return `Accepte deux fois le même dossier pour un expéditeur${NNBSP}: ${assistantName()} te proposera de le faire seul.`;
    },
    footer: 'Une règle en pause est gardée, sans s’appliquer. Supprimée, elle n’est plus jamais proposée.',
    enabled: 'Active',
    pausedTag: 'En pause',
    since: (day: string) => `depuis le ${day}`,
    uses: (n: number) => (n === 0 ? 'aucun mail encore' : `${n} ${pluralFr(n, 'mail', 'mails')}`),
    last: (subject: string, from: string, ago: string) => `Dernier${NNBSP}: « ${subject} » de ${from} · ${ago}`,
    delete: 'Supprimer',
    deleteTitle: `Supprimer cette règle${NNBSP}?`,
    deleteMessage: (rule: string) =>
      `${rule}. ${assistantName()} te demandera de nouveau à chaque fois, et ne proposera plus cette règle.`,
    deleted: 'Règle supprimée',
    pausedToast: 'Règle en pause',
    resumed: 'Règle réactivée',
  },
  activity: {
    title: (days: number) => `Activité · ${days} jours`,
    empty: (days: number) => `Rien de fait seul ces ${days} derniers jours.`,
    footer: 'Annuler remet le mail là d’où il venait, ou retire le drapeau. Rien n’est jamais supprimé.',
    undo: 'Annuler',
    undone: 'Annulé',
    undoneToast: 'Remis à sa place',
    noSubject: '(sans objet)',
  },
};

const en: typeof fr = {
  title: 'Mail',
  get subtitle() {
    return `What ${assistantName()} does to your emails by itself.`;
  },
  paused: 'Standing approvals are paused: no rule applies for now.',
  openApprovals: 'Approvals',
  off: 'Mail automations are turned off on your hub.',
  loading: 'Loading…',
  offers: {
    title: 'Offers',
    footer: 'A sender’s rule files only their emails, and only where a standing approval applies.',
    always: 'Always',
    never: 'No',
    accepted: 'Rule created',
    declined: 'Won’t be offered again',
  },
  rules: {
    title: 'Rules',
    empty: 'No rules yet.',
    get emptyDetail() {
      return `Accept the same folder twice for a sender: ${assistantName()} will offer to do it by itself.`;
    },
    footer: 'A paused rule is kept without applying. Deleted, it is never offered again.',
    enabled: 'On',
    pausedTag: 'Paused',
    since: (day: string) => `since ${day}`,
    uses: (n: number) => (n === 0 ? 'no email yet' : `${n} ${pluralEn(n, 'email', 'emails')}`),
    last: (subject: string, from: string, ago: string) => `Last: “${subject}” from ${from} · ${ago}`,
    delete: 'Delete',
    deleteTitle: 'Delete this rule?',
    deleteMessage: (rule: string) => `${rule}. ${assistantName()} will ask you each time again, and won’t offer this rule again.`,
    deleted: 'Rule deleted',
    pausedToast: 'Rule paused',
    resumed: 'Rule back on',
  },
  activity: {
    title: (days: number) => `Activity · ${days} days`,
    empty: (days: number) => `Nothing done by itself in the last ${days} days.`,
    footer: 'Undo puts the email back where it came from, or takes the flag off. Nothing is ever deleted.',
    undo: 'Undo',
    undone: 'Undone',
    undoneToast: 'Put back',
    noSubject: '(no subject)',
  },
};

export const mailCopy = localized({ fr, en });
