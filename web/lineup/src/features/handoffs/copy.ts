/** The words of Handoffs (the native `Handoffs.xcstrings`). */

import { assistantName } from '../../shared/assistant';

const NNBSP = ' ';
const plural = (n: number, one: string, other: string) => (Math.abs(n) < 2 ? one : other);

export const handoffsCopy = {
  title: 'Handoffs',
  new: 'Nouveau handoff',
  empty: 'Aucun handoff.',
  count: (n: number) => `${n} ${plural(n, 'handoff', 'handoffs')}`,
  iphone: 'l’iPhone',

  section: {
    forYou: 'À toi',
    open: 'Ouverts',
    closed: 'Terminés',
  },
  group: {
    general: 'Général',
  },

  dates: {
    today: 'aujourd’hui',
    tomorrow: 'demain',
    yesterday: 'hier',
    dayTime: (day: string, time: string) => `${day} ${time}`,
    dateAt: (day: string, time: string) => `${day} à ${time}`,
  },

  row: {
    from: (machine: string) => `de ${machine}`,
    for: (machine: string) => `pour ${machine}`,
    runsOn: (machine: string) => `s’exécute seul sur ${machine}`,
    runsAlone: 's’exécute seul',
    toSign: 'à signer sur un ordinateur',
  },

  status: {
    queued: 'en attente',
    running: 'en cours',
    done: 'terminé',
    needsYou: 'attend ta réponse',
    failed: 'échoué',
    scheduled: (when: string) => `prévu ${when}`,
    closedDone: 'terminé',
    canceled: 'annulé',
  },

  state: {
    open: 'Ouvert',
    openDetail: `À reprendre dans une session sur un ordinateur${NNBSP}:`,
    fromElsewhere: (machine: string) => `À reprendre, écrit sur ${machine}`,
    fromElsewhereDetail: `Reprends-le dans une session sur un ordinateur${NNBSP}:`,
    running: (machine: string) => `En cours sur ${machine}`,
    since: (when: string) => `Lancé ${when}`,
    needsYou: (machine: string) => `${machine} attend ta réponse`,
    needsYouDetail: `Le run s’est arrêté sur une question. Réponds en bas${NNBSP}: ta réponse est ajoutée à la note.`,
    failed: (machine: string) => `Échoué sur ${machine}`,
    failedDetail: `Lis le rapport, puis réponds en bas${NNBSP}: ta réponse est ajoutée à la note.`,
    unsignedDetail: `Non signé${NNBSP}: il ne repart qu’une fois signé sur un ordinateur (handoff.sh sign).`,
    done: (machine: string) => `Terminé sur ${machine}`,
    ended: (when: string) => `Rapport rendu ${when}`,
    queued: (machine: string) => `En attente de ${machine}`,
    queuedDetail: 'Il part dès que l’ordinateur se synchronise.',
    scheduled: (machine: string, when: string) => `Prévu sur ${machine} ${when}`,
    closedDone: 'Terminé',
    canceled: 'Annulé',
    closedAt: (when: string) => `Fermé ${when}`,
    get sendingToAssistant() {
      return `Envoi à ${assistantName()}…`;
    },
    sentToAssistant: (job: string) => `Envoyé à ${assistantName()} · job ${job}`,
  },

  chip: {
    from: (machine: string) => `De ${machine}`,
    written: (when: string) => `Écrit le ${when}`,
    repo: (repo: string) => `Dépôt ${repo}`,
    branch: (branch: string) => `Branche ${branch}`,
    runsOn: (machine: string) => `S’exécute sur ${machine}`,
    scope: (scope: string) => `Portée ${scope}`,
    for: (machine: string) => `Pour ${machine}`,
    signed: 'Signé',
  },

  scope: {
    read: 'lecture',
    review: 'revue postée',
    edit: 'édition',
    push: 'push',
  },

  detail: {
    runsAloneNote: `Ce handoff s’exécute seul sur un ordinateur${NNBSP}: il se change là-bas.`,
    deleted: 'Ce handoff a été supprimé.',
    report: (machine: string) => `Rapport de ${machine}`,
    reportEmpty: 'Rapport vide.',
    reply: 'Ta réponse',
    replies: 'Réponses',
  },

  action: {
    done: 'Terminer',
    cancel: 'Annuler le handoff',
    cancelShort: 'Annuler',
    restore: 'Restaurer',
    delete: 'Supprimer le handoff',
    deleteShort: 'Supprimer',
    edit: 'Modifier',
    reply: 'Répondre',
    readReport: 'Lire le rapport',
    copyCommand: 'Copier la commande de reprise',
    get sendToAssistant() {
      return `Envoyer à ${assistantName()}`;
    },
    more: 'Plus',
  },

  guard: {
    cancelTitle: `Annuler le handoff${NNBSP}?`,
    cancelMessage: (machine: string) => `Ce handoff tourne (ou va tourner) sur ${machine}. L’annuler n’arrête pas un run déjà lancé.`,
    cancelAction: 'Annuler quand même',
    cancelKeep: 'Garder',
    deleteTitle: `Supprimer le handoff${NNBSP}?`,
    deleteMessage: (machine: string) => `Ce handoff tourne (ou va tourner) sur ${machine}. Le supprimer n’arrête pas un run déjà lancé.`,
    deleteAction: 'Supprimer quand même',
    deleteKeep: 'Annuler',
  },

  reply: {
    placeholder: 'Répondre…',
    label: (machine: string) => `Réponse pour ${machine}`,
    send: 'Envoyer la réponse',
    footnote: 'Ta réponse est ajoutée à la note. Pour relancer le run, signe-le sur un ordinateur (handoff.sh sign), puis réponds de là-bas.',
    oneLine: 'La réponse est envoyée sur une seule ligne.',
  },

  assistant: {
    get needsRepo() {
      return `Ce handoff ne nomme aucun dépôt GitHub${NNBSP}: ${assistantName()} ne peut pas le lancer.`;
    },
    jobsOff: 'Les jobs de code sont coupés sur le serveur.',
    tooLong: `Trop long pour un job${NNBSP}: raccourcis l’objectif ou les prochaines étapes.`,
  },

  form: {
    title: 'Titre',
    repo: 'Dépôt',
    repoPrompt: 'propriétaire/nom',
    repoNone: 'Aucun',
    repoSuggestions: 'Dépôts connus',
    branch: 'Branche',
    branchPrompt: 'facultatif',
    space: 'Espace',
    goal: 'Objectif',
    goalPrompt: 'Ce qu’il faut obtenir',
    where: 'Où ça en est',
    wherePrompt: 'Facultatif',
    next: 'Prochaines étapes',
    nextPrompt: 'Une étape par ligne',
    body: 'Texte',
    monospaced: 'Police à chasse fixe',
    monospacedShort: 'Chasse fixe',
    create: 'Créer le handoff',
    save: 'Enregistrer',
    cancel: 'Annuler',
    footnote: `Écrit depuis l’app, non signé${NNBSP}: il ne s’exécute jamais seul.`,
    counter: (count: string, limit: string) => `${count} / ${limit}`,
    errorTitle: 'Il faut un titre.',
    errorRepo: 'Le dépôt s’écrit propriétaire/nom.',
    errorGoal: 'Il faut un objectif.',
    errorNext: 'Il faut au moins une prochaine étape.',
    editTitle: 'Modifier le handoff',
    currentVersion: 'Dernière version',
    discardTitle: `Abandonner les modifications${NNBSP}?`,
    discardConfirm: 'Abandonner',
    discardKeep: 'Continuer la saisie',
  },

  toast: {
    done: 'Handoff terminé',
    canceled: 'Handoff annulé',
    restored: 'Handoff restauré',
    deleted: 'Handoff supprimé',
    created: 'Handoff créé',
    saved: 'Handoff enregistré',
    replied: 'Réponse ajoutée à la note',
    commandCopied: 'Commande de reprise copiée',
    sentToAssistant: (job: string) => `${assistantName()} lance le job ${job}`,
    alreadySentToAssistant: (job: string) => `${assistantName()} a déjà le job ${job}`,
    undo: 'Annuler',
  },
};
