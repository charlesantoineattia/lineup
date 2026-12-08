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

const es: typeof fr = {
  get action() {
    return `Enviar a ${assistantName()}…`;
  },
  get title() {
    return `Enviar a ${assistantName()}`;
  },
  get message() {
    return `Mensaje para ${assistantName()}`;
  },
  send: 'Enviar',
  get footnote() {
    return `${assistantName()} lo recibe como si lo escribieras en el chat, y responde allí.`;
  },
  shortened: (kind: AssistantItemKind, limit: string) =>
    kind === 'handoff'
      ? `El texto del handoff se ha acortado para caber en ${limit} caracteres.`
      : `El texto del recordatorio se ha acortado para caber en ${limit} caracteres.`,
  counter: (n: string, limit: string) => `${n} de ${limit}`,
  get sent() {
    return `Enviado a ${assistantName()}`;
  },
  get disabled() {
    return `No hay ningún chat conectado en el servidor: ${assistantName()} no puede responder.`;
  },

  prompt: {
    reminder: (title: string) => `Ocúpate de este recordatorio: «${title}»`,
    handoff: (title: string) => `Ocúpate de este handoff: «${title}»`,
    when: (value: string) => `Cuándo: ${value}`,
    at: (day: string, time: string) => `${day} a las ${time}`,
    next: (rule: string, next: string) => `${rule}, la próxima vez el ${next}`,
    until: (when: string, until: string) => `${when}, ${until}`,
    reminderQuoted: 'El recordatorio, tal como está escrito:',
    handoffQuoted: 'El handoff, tal como está escrito:',
    cut: '[…]',
  },
};

const zh: typeof fr = {
  get action() {
    return `发送给${assistantName()}…`;
  },
  get title() {
    return `发送给${assistantName()}`;
  },
  get message() {
    return `给${assistantName()}的消息`;
  },
  send: '发送',
  get footnote() {
    return `${assistantName()}收到它就像你在聊天里写的一样，并会在那里回复。`;
  },
  shortened: (kind: AssistantItemKind, limit: string) =>
    kind === 'handoff'
      ? `交接的文本已缩短到 ${limit} 个字符以内。`
      : `提醒的文本已缩短到 ${limit} 个字符以内。`,
  counter: (n: string, limit: string) => `${n} / ${limit}`,
  get sent() {
    return `已发送给${assistantName()}`;
  },
  get disabled() {
    return `服务器上没有接入聊天：${assistantName()}无法回复。`;
  },

  prompt: {
    reminder: (title: string) => `处理这个提醒：“${title}”`,
    handoff: (title: string) => `处理这个交接：“${title}”`,
    when: (value: string) => `时间：${value}`,
    at: (day: string, time: string) => `${day} ${time}`,
    next: (rule: string, next: string) => `${rule}，下次是 ${next}`,
    until: (when: string, until: string) => `${when}，${until}`,
    reminderQuoted: '提醒原文：',
    handoffQuoted: '交接原文：',
    cut: '[…]',
  },
};

export const assistantCopy = localized({ fr, en, es, zh });
