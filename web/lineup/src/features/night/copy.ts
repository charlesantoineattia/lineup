/** The words of Portrait and Rêves (docs/hub-api.md §21, §22). */

import { assistantName } from '../../shared/assistant';

/** The narrow no-break space French puts before ? ! : ; */
const NB = ' ';

const plural = (n: number, one: string, other: string) => (Math.abs(n) < 2 ? one : other);

export const nightCopy = {
  loading: 'Chargement…',
  cancel: 'Annuler',
  save: 'Enregistrer',
  keep: 'Garder',
  drop: 'Écarter',
  kept: 'Gardé',
  dropped: 'Écarté',
  reword: 'Reformuler',
  forget: 'Oublier',
  undo: 'Annuler',
  changedElsewhere: `Ça a changé entre-temps${NB}: voici la version à jour.`,
  refused: `Le hub a refusé${NB}: pas de lien, d’adresse ni de mot de passe dans une ligne.`,
  answered: 'Déjà répondu depuis un autre appareil.',
  memoryOff: 'La mémoire n’est pas en place sur le hub.',

  portrait: {
    title: 'Portrait',
    get intro() {
      return `Ce que ${assistantName()} a appris de toi. Rien de ce qu’il devine ne devient un fait sans ton oui.`;
    },
    off: 'Le portrait n’est pas en place sur le hub.',

    waiting: 'Proposé cette nuit',
    waitingFooter: (night: string) =>
      `Écrit la nuit du ${night}${NB}: garde, écarte ou reformule chaque ligne, puis adopte-le. Rien n’est lu avant.`,
    whatMoved: 'Ce qui a bougé',
    adopt: 'Adopter',
    adoptCount: (kept: number, total: number) => `Adopter ${kept} ${plural(kept, 'ligne', 'lignes')} sur ${total}`,
    refuse: 'Refuser',
    refuseTitle: `Refuser ce portrait${NB}?`,
    get refuseMessage() {
      return `${assistantName()} le laisse de côté. Le portrait adopté, s’il y en a un, reste.`;
    },
    adopted: 'Portrait adopté',
    refused: 'Portrait refusé',
    allDropped: `Toutes les lignes sont écartées${NB}: refuse le portrait plutôt.`,

    mine: 'Ton portrait',
    since: (day: string) => `Adopté le ${day} · lu à chaque demande, comme un portrait, jamais comme un ordre.`,
    noPortrait: 'Pas encore de portrait. Il s’écrit une fois par semaine, à partir de quelques jours de demandes.',
    forgetLineTitle: `Oublier cette ligne${NB}?`,
    forgetLineMessage: (text: string) => `« ${text} » ne sera plus lue.`,
    lineForgotten: 'Ligne oubliée',
    lineReworded: 'Ligne reformulée',
    forgetAll: 'Oublier tout le portrait',
    forgetAllTitle: `Oublier ton portrait${NB}?`,
    get forgetAllMessage() {
      return `${assistantName()} ne lira plus aucun portrait. Celui qui attend, s’il y en a un, reste.`;
    },
    forgotten: 'Portrait oublié',

    memory: 'Ce que je retiens',
    get memoryFooter() {
      return `Les faits que ${assistantName()} lit à chaque demande, retenus quand tu l’as demandé.`;
    },
    memoryEmpty: 'Rien de retenu pour l’instant.',
    memoryUnavailable: 'La mémoire n’a pas pu être lue. Réessaie dans un moment.',
    factSince: (day: string) => `Retenu le ${day}`,
    factUntil: (day: string) => `jusqu’au ${day}`,
    forgetFactTitle: `Oublier ce fait${NB}?`,
    get forgetFactMessage() {
      return `${assistantName()} ne s’en souviendra plus.`;
    },
    factForgotten: 'Fait oublié',
    factReworded: 'Fait reformulé',

    toKeep: `À retenir${NB}?`,
    toKeepFooter: 'Proposé par la nuit, à partir de tes demandes. Rien n’entre dans la mémoire sans ton oui.',
    proposedOn: (day: string) => `Proposé la nuit du ${day}`,
    retain: 'Retenir',
    retained: 'Retenu',

    guesses: 'Tes journées devinées',
    record: (hits: number, checked: number, days: number) =>
      `${hits} sur ${checked} ${plural(checked, 'devinette juste', 'devinettes justes')} en ${days} jours`,
    noRecord: 'Aucune devinette vérifiée pour l’instant.',
    sure: (hits: number, checked: number, from: number) =>
      `Les sûres (${Math.round(from * 100)}${NB}% et plus)${NB}: ${hits} sur ${checked}`,
    get told() {
      return `Le briefing en parle${NB}: elles se sont assez souvent vérifiées.`;
    },
    notTold: 'Silencieuses tant qu’elles ne se vérifient pas assez souvent.',
    today: 'Aujourd’hui',
    todayEmpty: 'Rien de deviné pour aujourd’hui.',
    recent: 'Les derniers jours',
    confidence: (value: number) => `${Math.round(value * 100)}${NB}%`,
    cameTrue: 'Juste',
    missed: 'Ratée',
    unchecked: 'À vérifier',

    approvals: 'Ce que je fais sans demander',
    approvalsEmpty: 'Rien pour l’instant.',
    approvalsAll: 'Tout voir',
    revoke: 'Retirer',
    revokeTitle: `Retirer cette autorisation${NB}?`,
    get revokeMessage() {
      return `${assistantName()} te demandera de nouveau à chaque fois.`;
    },
    revoked: 'Autorisation retirée',
  },

  dreams: {
    title: 'Rêves',
    get intro() {
      return `Ce à quoi ${assistantName()} a pensé la nuit. Rien ne se fait sans ton oui.`;
    },
    off: 'Les rêves ne sont pas en place sur le hub.',
    lastNight: 'Cette nuit',
    get lastNightEmpty() {
      return `Rien de cette nuit${NB}: ${assistantName()} ne garde que ce qui vaut la peine.`;
    },
    before: 'Les nuits d’avant',
    get empty() {
      return `Aucun rêve encore. Chaque nuit, ${assistantName()} repense à ta journée et ne garde que ce qui vaut la peine.`;
    },
    night: (day: string) => `Nuit du ${day}`,
    told: (time: string) => `Raconté à ${time}`,
    notTold: 'Pas encore raconté',
    proposal: 'Proposition',
    toReminder: 'En faire un rappel',
    facts: 'Ce que je retiendrais',
    idea: 'Une idée pour toi',
    ideaTaken: 'Tu l’as reprise',
    ideaNotTaken: 'Pas reprise',
    dreamKept: 'Rêve gardé',
    dreamDropped: 'Rêve écarté',
    ideaKept: 'Idée gardée',
    ideaDropped: 'Idée écartée',
    factKept: 'Retenu',
    factDropped: 'Écarté',
  },
};
