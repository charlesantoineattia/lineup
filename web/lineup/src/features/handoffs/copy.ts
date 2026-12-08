/** The words of Handoffs (the native `Handoffs.xcstrings`). */

import { assistantName } from '../../shared/assistant';
import { localized, pluralEn, pluralFr } from '../../shared/i18n';

const NNBSP = ' ';

const fr = {
  title: 'Handoffs',
  new: 'Nouveau handoff',
  empty: 'Aucun handoff.',
  count: (n: number) => `${n} ${pluralFr(n, 'handoff', 'handoffs')}`,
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
    sendKey: 'Ctrl Entrée',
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

const en: typeof fr = {
  title: 'Handoffs',
  new: 'New handoff',
  empty: 'No handoffs.',
  count: (n: number) => `${n} ${pluralEn(n, 'handoff', 'handoffs')}`,
  iphone: 'the iPhone',

  section: {
    forYou: 'For you',
    open: 'Open',
    closed: 'Closed',
  },
  group: {
    general: 'General',
  },

  dates: {
    today: 'today',
    tomorrow: 'tomorrow',
    yesterday: 'yesterday',
    dayTime: (day: string, time: string) => `${day} ${time}`,
    dateAt: (day: string, time: string) => `${day} at ${time}`,
  },

  row: {
    from: (machine: string) => `from ${machine}`,
    for: (machine: string) => `for ${machine}`,
    runsOn: (machine: string) => `runs by itself on ${machine}`,
    runsAlone: 'runs by itself',
    toSign: 'to sign on a computer',
  },

  status: {
    queued: 'waiting',
    running: 'running',
    done: 'done',
    needsYou: 'waiting for your answer',
    failed: 'failed',
    scheduled: (when: string) => `scheduled ${when}`,
    closedDone: 'done',
    canceled: 'cancelled',
  },

  state: {
    open: 'Open',
    openDetail: 'To pick up in a session on a computer:',
    fromElsewhere: (machine: string) => `To pick up, written on ${machine}`,
    fromElsewhereDetail: 'Pick it up in a session on a computer:',
    running: (machine: string) => `Running on ${machine}`,
    since: (when: string) => `Started ${when}`,
    needsYou: (machine: string) => `${machine} is waiting for your answer`,
    needsYouDetail: 'The run stopped on a question. Answer below: your answer is added to the note.',
    failed: (machine: string) => `Failed on ${machine}`,
    failedDetail: 'Read the report, then answer below: your answer is added to the note.',
    unsignedDetail: 'Not signed: it only starts again once signed on a computer (handoff.sh sign).',
    done: (machine: string) => `Done on ${machine}`,
    ended: (when: string) => `Reported ${when}`,
    queued: (machine: string) => `Waiting for ${machine}`,
    queuedDetail: 'It starts as soon as the computer syncs.',
    scheduled: (machine: string, when: string) => `Scheduled on ${machine} ${when}`,
    closedDone: 'Done',
    canceled: 'Cancelled',
    closedAt: (when: string) => `Closed ${when}`,
    get sendingToAssistant() {
      return `Sending to ${assistantName()}…`;
    },
    sentToAssistant: (job: string) => `Sent to ${assistantName()} · job ${job}`,
  },

  chip: {
    from: (machine: string) => `From ${machine}`,
    written: (when: string) => `Written on ${when}`,
    repo: (repo: string) => `Repo ${repo}`,
    branch: (branch: string) => `Branch ${branch}`,
    runsOn: (machine: string) => `Runs on ${machine}`,
    scope: (scope: string) => `Scope ${scope}`,
    for: (machine: string) => `For ${machine}`,
    signed: 'Signed',
  },

  scope: {
    read: 'read',
    review: 'posted review',
    edit: 'edit',
    push: 'push',
  },

  detail: {
    runsAloneNote: 'This handoff runs by itself on a computer: it’s changed there.',
    deleted: 'This handoff was deleted.',
    report: (machine: string) => `Report from ${machine}`,
    reportEmpty: 'Empty report.',
    reply: 'Your answer',
    replies: 'Answers',
  },

  action: {
    done: 'Close',
    cancel: 'Cancel handoff',
    cancelShort: 'Cancel',
    restore: 'Restore',
    delete: 'Delete handoff',
    deleteShort: 'Delete',
    edit: 'Edit',
    reply: 'Answer',
    readReport: 'Read the report',
    copyCommand: 'Copy the pick-up command',
    get sendToAssistant() {
      return `Send to ${assistantName()}`;
    },
    more: 'More',
  },

  guard: {
    cancelTitle: 'Cancel the handoff?',
    cancelMessage: (machine: string) => `This handoff runs (or will run) on ${machine}. Cancelling it doesn’t stop a run already started.`,
    cancelAction: 'Cancel anyway',
    cancelKeep: 'Keep',
    deleteTitle: 'Delete the handoff?',
    deleteMessage: (machine: string) => `This handoff runs (or will run) on ${machine}. Deleting it doesn’t stop a run already started.`,
    deleteAction: 'Delete anyway',
    deleteKeep: 'Cancel',
  },

  reply: {
    placeholder: 'Answer…',
    label: (machine: string) => `Answer for ${machine}`,
    send: 'Send the answer',
    sendKey: 'Ctrl Enter',
    footnote: 'Your answer is added to the note. To start the run again, sign it on a computer (handoff.sh sign), then answer from there.',
    oneLine: 'The answer is sent on a single line.',
  },

  assistant: {
    get needsRepo() {
      return `This handoff names no GitHub repo: ${assistantName()} can’t start it.`;
    },
    jobsOff: 'Code jobs are turned off on the server.',
    tooLong: 'Too long for a job: shorten the goal or the next steps.',
  },

  form: {
    title: 'Title',
    repo: 'Repo',
    repoPrompt: 'owner/name',
    repoNone: 'None',
    repoSuggestions: 'Known repos',
    branch: 'Branch',
    branchPrompt: 'optional',
    space: 'Space',
    goal: 'Goal',
    goalPrompt: 'What it should achieve',
    where: 'Where it stands',
    wherePrompt: 'Optional',
    next: 'Next steps',
    nextPrompt: 'One step per line',
    body: 'Text',
    monospaced: 'Monospaced font',
    monospacedShort: 'Monospaced',
    create: 'Create handoff',
    save: 'Save',
    cancel: 'Cancel',
    footnote: 'Written from the app, not signed: it never runs by itself.',
    counter: (count: string, limit: string) => `${count} / ${limit}`,
    errorTitle: 'A title is needed.',
    errorRepo: 'Write the repo as owner/name.',
    errorGoal: 'A goal is needed.',
    errorNext: 'At least one next step is needed.',
    editTitle: 'Edit handoff',
    currentVersion: 'Latest version',
    discardTitle: 'Discard your changes?',
    discardConfirm: 'Discard',
    discardKeep: 'Keep editing',
  },

  toast: {
    done: 'Handoff closed',
    canceled: 'Handoff cancelled',
    restored: 'Handoff restored',
    deleted: 'Handoff deleted',
    created: 'Handoff created',
    saved: 'Handoff saved',
    replied: 'Answer added to the note',
    commandCopied: 'Pick-up command copied',
    sentToAssistant: (job: string) => `${assistantName()} is starting job ${job}`,
    alreadySentToAssistant: (job: string) => `${assistantName()} already has job ${job}`,
    undo: 'Undo',
  },
};

export const handoffsCopy = localized({ fr, en });
