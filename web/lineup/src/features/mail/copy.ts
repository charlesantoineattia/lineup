/** The words of the Mails screen (the native `Mails` table). The rule sentences are the hub's. */

import { assistantName } from '../../shared/assistant';
import { localized, pluralEn, pluralEs, pluralFr } from '../../shared/i18n';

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
    proposesTag: 'Proposé à chaque fois',
    proposesWhy: `Un expéditeur peut se faire passer pour un autre${NNBSP}: pour l’instant, chacun de ses mails t’est proposé d’un tap.`,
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
    proposesTag: 'Proposed each time',
    proposesWhy: 'A sender can pretend to be someone else: for now each of their emails is proposed to you, one tap.',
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

const es: typeof fr = {
  title: 'Correo',
  get subtitle() {
    return `Lo que ${assistantName()} hace solo en tus correos.`;
  },
  paused: 'Las autorizaciones permanentes están en pausa: ninguna regla se aplica por ahora.',
  openApprovals: 'Autorizaciones',
  off: 'Las automatizaciones del correo están desactivadas en tu hub.',
  loading: 'Cargando…',
  offers: {
    title: 'Propuestas',
    footer: 'Una regla de remitente solo archiva sus correos, y solo donde se aplica una autorización permanente.',
    always: 'Siempre',
    never: 'No',
    accepted: 'Regla creada',
    declined: 'No se volverá a proponer',
  },
  rules: {
    title: 'Reglas',
    empty: 'Aún no hay reglas.',
    get emptyDetail() {
      return `Acepta dos veces la misma carpeta para un remitente: ${assistantName()} te propondrá hacerlo solo.`;
    },
    footer: 'Una regla en pausa se conserva sin aplicarse. Eliminada, no se vuelve a proponer.',
    enabled: 'Activa',
    pausedTag: 'En pausa',
    proposesTag: 'Propuesto cada vez',
    proposesWhy: 'Un remitente puede hacerse pasar por otro: por ahora cada uno de sus correos se te propone, con un toque.',
    since: (day: string) => `desde el ${day}`,
    uses: (n: number) => (n === 0 ? 'ningún correo aún' : `${n} ${pluralEs(n, 'correo', 'correos')}`),
    last: (subject: string, from: string, ago: string) => `Último: «${subject}» de ${from} · ${ago}`,
    delete: 'Eliminar',
    deleteTitle: '¿Eliminar esta regla?',
    deleteMessage: (rule: string) =>
      `${rule}. ${assistantName()} te volverá a preguntar cada vez y no volverá a proponer esta regla.`,
    deleted: 'Regla eliminada',
    pausedToast: 'Regla en pausa',
    resumed: 'Regla reactivada',
  },
  activity: {
    title: (days: number) => `Actividad · ${days} días`,
    empty: (days: number) => `Nada hecho solo en los últimos ${days} días.`,
    footer: 'Deshacer devuelve el correo a donde estaba, o quita la marca. Nunca se elimina nada.',
    undo: 'Deshacer',
    undone: 'Deshecho',
    undoneToast: 'Devuelto a su sitio',
    noSubject: '(sin asunto)',
  },
};

const zh: typeof fr = {
  title: '邮件',
  get subtitle() {
    return `${assistantName()} 在你的邮件上自动执行的操作。`;
  },
  paused: '长期授权已暂停：目前不会应用任何规则。',
  openApprovals: '授权',
  off: '你的中枢已关闭邮件自动化。',
  loading: '加载中…',
  offers: {
    title: '建议',
    footer: '发件人规则只归档该发件人的邮件，且仅在长期授权适用时进行。',
    always: '始终',
    never: '不',
    accepted: '规则已创建',
    declined: '不会再提议',
  },
  rules: {
    title: '规则',
    empty: '还没有规则。',
    get emptyDetail() {
      return `为同一发件人两次接受同一文件夹：${assistantName()} 会提议自动完成。`;
    },
    footer: '暂停的规则会保留但不生效。删除后不会再提议。',
    enabled: '已启用',
    pausedTag: '已暂停',
    proposesTag: '每次都会提议',
    proposesWhy: '发件人可能冒充他人：目前其每封邮件都会向你提议，轻点一下即可。',
    since: (day: string) => `自 ${day} 起`,
    uses: (n: number) => (n === 0 ? '尚无邮件' : `${n} 封邮件`),
    last: (subject: string, from: string, ago: string) => `最近：来自 ${from} 的“${subject}” · ${ago}`,
    delete: '删除',
    deleteTitle: '删除这条规则？',
    deleteMessage: (rule: string) => `${rule}。${assistantName()} 每次都会再询问你，并且不会再提议这条规则。`,
    deleted: '规则已删除',
    pausedToast: '规则已暂停',
    resumed: '规则已恢复',
  },
  activity: {
    title: (days: number) => `活动 · ${days} 天`,
    empty: (days: number) => `最近 ${days} 天没有自动执行任何操作。`,
    footer: '撤销会把邮件放回原处，或取消标记。不会删除任何内容。',
    undo: '撤销',
    undone: '已撤销',
    undoneToast: '已放回原处',
    noSubject: '（无主题）',
  },
};

export const mailCopy = localized({ fr, en, es, zh });
