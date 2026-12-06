/**
 * The words of « Envoyer à <assistant>… » on a reminder or a handoff.
 * `NNBSP` is the narrow no-break space before ? ! : ; and inside « ».
 */

import { assistantName } from '../../shared/assistant';

const NNBSP = ' ';

export type AssistantItemKind = 'reminder' | 'handoff';

export const assistantCopy = {
  get action() {
    return `Envoyer à ${assistantName()}…`;
  },
  get title() {
    return `Envoyer à ${assistantName()}`;
  },
  get message() {
    return `Message à ${assistantName()}`;
  },
  send: 'Envoyer',
  get footnote() {
    return `${assistantName()} le reçoit comme si tu l’écrivais dans le chat, et y répond là-bas.`;
  },
  shortened: (kind: AssistantItemKind, limit: string) =>
    kind === 'handoff'
      ? `Le texte du handoff a été raccourci pour tenir en ${limit} caractères.`
      : `Le texte du rappel a été raccourci pour tenir en ${limit} caractères.`,
  counter: (n: string, limit: string) => `${n} sur ${limit}`,
  get sent() {
    return `Envoyé à ${assistantName()}`;
  },
  /** The server has no chat to answer in (`503 disabled`). */
  get disabled() {
    return `Aucun chat n’est branché sur le serveur${NNBSP}: ${assistantName()} ne peut pas répondre.`;
  },

  prompt: {
    reminder: (title: string) => `Occupe-toi de ce rappel${NNBSP}: «${NNBSP}${title}${NNBSP}»`,
    handoff: (title: string) => `Occupe-toi de ce handoff${NNBSP}: «${NNBSP}${title}${NNBSP}»`,
    when: (value: string) => `Quand${NNBSP}: ${value}`,
    at: (day: string, time: string) => `${day} à ${time}`,
    next: (rule: string, next: string) => `${rule}, prochaine fois le ${next}`,
    until: (when: string, until: string) => `${when}, ${until}`,
    reminderQuoted: `Le rappel, tel qu’il est écrit${NNBSP}:`,
    handoffQuoted: `Le handoff, tel qu’il est écrit${NNBSP}:`,
    cut: '[…]',
  },
};
