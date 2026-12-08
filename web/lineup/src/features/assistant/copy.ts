/**
 * The words of « Envoyer à <assistant>… » on a reminder or a handoff.
 * `NNBSP` is the narrow no-break space before ? ! : ; and inside « ».
 */

import { assistantName } from '../../shared/assistant';
import { localized } from '../../shared/i18n';

const NNBSP = ' ';

export type AssistantItemKind = 'reminder' | 'handoff';

const fr = {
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

const en: typeof fr = {
  get action() {
    return `Send to ${assistantName()}…`;
  },
  get title() {
    return `Send to ${assistantName()}`;
  },
  get message() {
    return `Message to ${assistantName()}`;
  },
  send: 'Send',
  get footnote() {
    return `${assistantName()} gets it as if you wrote it in the chat, and answers there.`;
  },
  shortened: (kind: AssistantItemKind, limit: string) =>
    kind === 'handoff'
      ? `The handoff’s text was shortened to fit in ${limit} characters.`
      : `The reminder’s text was shortened to fit in ${limit} characters.`,
  counter: (n: string, limit: string) => `${n} of ${limit}`,
  get sent() {
    return `Sent to ${assistantName()}`;
  },
  get disabled() {
    return `No chat is connected on the server: ${assistantName()} can’t answer.`;
  },

  prompt: {
    reminder: (title: string) => `Take care of this reminder: “${title}”`,
    handoff: (title: string) => `Take care of this handoff: “${title}”`,
    when: (value: string) => `When: ${value}`,
    at: (day: string, time: string) => `${day} at ${time}`,
    next: (rule: string, next: string) => `${rule}, next on ${next}`,
    until: (when: string, until: string) => `${when}, ${until}`,
    reminderQuoted: 'The reminder, as written:',
    handoffQuoted: 'The handoff, as written:',
    cut: '[…]',
  },
};

export const assistantCopy = localized({ fr, en });
