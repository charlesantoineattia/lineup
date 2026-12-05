/**
 * The words of the Pro dev screens (pull requests, review requests, pipelines, issues), from
 * the native app's `Dev` table (`apple/App/Shared/Features/Dev/Dev.xcstrings`) and the few
 * `Handoffs` and `Common` words its sheets borrow.
 */

import { assistantName } from '../../shared/assistant';

const plural = (n: number, one: string, other: string) => (Math.abs(n) < 2 ? one : other);

export const devCopy = {
  pullRequests: 'Pull requests',
  reviews: 'Revues demandées',
  pipelines: 'Pipelines',
  issues: 'Issues',
  more: 'Plus',

  waiting: {
    conflict_fix: 'Conflit à résoudre',
    ci_requeue: 'CI à relancer',
    ci_fix: 'CI à réparer',
    changes_from_us: 'Modifications demandées',
    mergeFirst: (n: number) => `Attend la fusion de #${n}`,
    mergeFirstUnknown: 'Attend la fusion d’une autre PR',
    ci: 'CI en cours',
    review: 'En attente de revue',
    review_then_ci_requeue: 'En attente de revue, puis CI à relancer',
    merge: 'Prête à fusionner',
    merged: 'Fusionnée',
    closed: 'Fermée',
    abandoned: 'Abandonnée',
  },
  prOpen: 'Ouverte',

  section: {
    attention: 'À traiter',
    review: 'À relire',
    others: 'En attente des autres',
    ready: 'Approuvées, en attente de fusion',
    parked: 'De côté',
    recent: 'Fusionnées ou fermées récemment',
    readyCount: (n: number) => `${n} ${plural(n, 'prête à fusionner', 'prêtes à fusionner')}`,
    collapsed: 'replié',
    expanded: 'déplié',
    header: (title: string, n: number) => `${title} (${n})`,
  },
  repoLabel: (repo: string) => `Dépôt ${repo}`,

  check: {
    passed: 'réussi',
    failed: 'échoué',
    broken: 'cassé',
    expired: 'expiré',
    skipped: 'ignoré',
    queued: 'en file',
    running: 'en cours',
    unknown: 'état inconnu',
    required: 'requise',
    optional: 'optionnelle',
    rerunLabel: (name: string) => `Relancer ${name}`,
    openSteps: (name: string) => `Étapes et journal de ${name}`,
    ended: (ago: string) => `Terminé ${ago}`,
    loading: 'Chargement des étapes…',
    log: 'Journal',
    copyLog: 'Copier',
    logStep: (step: string) => `Lignes de l’étape « ${step} »`,
    logTail: 'Dernières lignes du journal',
    logLabel: (n: number) => `Journal, ${n} ${plural(n, 'ligne', 'lignes')}`,
    logTruncated: 'Extrait seulement : le journal complet est sur GitHub.',
    logUnavailable: 'GitHub n’a pas donné le journal de ce job : il a pu expirer. Les étapes restent visibles.',
    noSteps: 'GitHub ne donne aucune étape pour ce job.',
    stepsComing: 'Le job démarre : ses étapes arrivent.',
    notActions:
      'Ce contrôle n’est pas un job GitHub Actions de ce dépôt : son détail se lit sur le site qui l’a posé.',
    adoHostOnly: 'Azure DevOps n’est relevé que par un ordinateur : le détail de ce contrôle se lit dans Azure DevOps.',
    offline: 'Hors ligne : les étapes se chargent au retour du réseau.',
    offlineCached: 'Hors ligne : étapes lues plus tôt.',
    failedAt: (step: string) => `Échoué à l’étape « ${step} ».`,
    passedIn: (duration: string) => `Réussi en ${duration}.`,
    runningSentence: 'En cours sur GitHub.',
    backTo: (ref: string) => `Revenir à ${ref}`,
  },

  ci: {
    failed: 'CI échouée',
    green: 'CI au vert',
    greenRequired: 'CI requise au vert',
    running: 'CI en cours',
    none: 'Pas de CI',
    noChecks: 'Aucun contrôle sur cette PR.',
    optionalFailed: (n: number) => `${n} ${plural(n, 'optionnelle échouée', 'optionnelles échouées')}`,
  },

  vote: {
    approved: 'a approuvé',
    'approved with suggestions': 'a approuvé avec suggestions',
    'waiting for author': 'attend l’auteur',
    rejected: 'a refusé',
    'changes requested': 'modifications demandées',
    unknown: 'a voté',
  } as Record<string, string>,
  approvals: (n: number) => `${n} ${plural(n, 'approbation', 'approbations')}`,
  after: (n: number) => `après #${n}`,

  run: {
    queued: 'en file',
    running: 'en cours',
    succeeded: 'réussi',
    'partially succeeded': 'réussi avec avertissements',
    failed: 'échoué',
    canceled: 'annulé',
    unknown: 'état inconnu',
  } as Record<string, string>,
  trigger: {
    manual: 'manuel',
    push: 'push',
    unknown: 'autre',
  } as Record<string, string>,
  runAcked: 'acquitté',
  runLastSeen: (time: string) => `vu pour la dernière fois à ${time}`,
  runRunningSentence: (duration: string) => `En cours depuis ${duration}.`,
  runRerunOffline: 'Relancer : indisponible hors ligne.',

  step: {
    succeeded: 'réussie',
    passed: 'réussie',
    issues: 'avec avertissements',
    failed: 'échouée',
    canceled: 'annulée',
    skipped: 'ignorée',
    running: 'en cours',
    queued: 'en attente',
    unknown: 'état inconnu',
  } as Record<string, string>,
  steps: {
    failedLines: 'Lignes en erreur',
    running: 'Les étapes arrivent quand l’exécution se termine.',
    starting: 'Les étapes s’affichent dès que l’exécution démarre.',
    unavailable: 'Aucune étape enregistrée : aucun ordinateur ne les a encore envoyées.',
  },

  issue: {
    open: 'ouverte',
    closed: 'fermée',
    closedCompleted: 'fermée (terminée)',
    closedNotPlanned: 'fermée (non planifiée)',
    comments: (n: number) => `${n} ${plural(n, 'commentaire', 'commentaires')}`,
    by: (author: string) => `Ouverte par ${author}`,
    updated: (ago: string) => `Mise à jour ${ago}`,
    sentenceUpdated: (state: string) => `${state}, avec du nouveau.`,
    repoMenu: (repo: string) => `Actions du dépôt ${repo}`,
    changeComment: 'nouveau commentaire',
    changeCommentBy: (who: string) => `nouveau commentaire de ${who}`,
    changeCommentElided: (who: string) => `nouveau commentaire d’${who}`,
    changeLabeled: (label: string) => `étiquette ${label}`,
    changeUnlabeled: (label: string) => `étiquette ${label} retirée`,
    changeReopened: 'rouverte',
  },

  change: {
    someone: 'Quelqu’un',
    bot: '(bot)',
    check: 'Contrôle mis à jour',
    checkFailed: 'Un contrôle a échoué',
    checkPassed: 'Un contrôle est passé',
    ciGreen: 'CI passée au vert',
    conflict: 'Conflit avec la branche cible',
    commentBy: (who: string) => `Commentaire de ${who}`,
    commentElided: (who: string) => `Commentaire d’${who}`,
    voted: (who: string) => `${who} a voté`,
    merged: 'Fusionnée',
    closed: 'Fermée',
    abandoned: 'Abandonnée',
    reopened: 'Rouverte',
    labeled: (label: string) => `Étiquette ${label}`,
    unlabeled: (label: string) => `Étiquette ${label} retirée`,
  },

  note: {
    'opened by you': 'ouverte par toi',
    'approved by you': 'approuvée par toi',
    'assigned to you': 'assignée à toi',
    'review requested': 'revue demandée',
  } as Record<string, string>,

  review: {
    waiting: 'ta revue',
    by: (author: string) => `par ${author}`,
    sentence: 'Ta revue est demandée.',
    updated: (ago: string) => `Mise à jour ${ago}`,
    next: 'Ensuite',
    trackDetail: 'La PR rejoint ta liste et sa CI est suivie.',
    delegateDetail: 'Un handoff que tu reprends sur l’ordinateur.',
  },

  state: {
    conflict: (target: string) => `Conflit avec ${target}.`,
    acked: 'Acquittée jusqu’à ce qu’elle change',
    ackedUntil: (day: string) => `Acquittée jusqu’au ${day}`,
    parked: 'De côté',
    parkedSince: (day: string) => `De côté depuis le ${day}`,
    runAcked: 'Acquitté jusqu’à ce qu’il change',
    runAckedUntil: (day: string) => `Acquitté jusqu’au ${day}`,
  },
  ackPhrase: {
    until: (day: string) => `acquittée jusqu’au ${day}`,
    open: 'acquittée jusqu’à ce qu’elle change',
  },

  ado: {
    hostOnly: 'Approuver, fusionner et relancer : depuis Azure DevOps uniquement.',
    runHostOnly: 'Relancer : depuis Azure DevOps uniquement.',
    seen: (ago: string) => `Azure DevOps · vu par l’ordinateur ${ago}.`,
  },

  detail: {
    news: 'Nouveautés',
    ci: 'CI',
    votes: 'Votes',
    description: 'Description',
    noDescription: 'Aucune description.',
    showAll: 'Afficher tout',
    showLess: 'Réduire',
    infos: 'Infos',
    steps: 'Étapes',
    count: (title: string, n: number) => `${title} (${n})`,
    actions: 'Actions',
  },

  info: {
    branches: 'Branches',
    branch: 'Branche',
    tracked: 'Suivie',
    updated: 'Mise à jour',
    checked: 'Vérifiée',
    target: 'Cible',
    reviewed: 'Relue par toi',
    yes: 'Oui',
    no: 'Non',
    pipeline: 'Pipeline',
    trigger: 'Déclencheur',
    commit: 'Commit',
    duration: 'Durée',
    started: 'Démarré',
    requestedBy: 'Demandé par',
    repo: 'Dépôt',
    comments: 'Commentaires',
    closed: 'Fermée',
  },

  action: {
    ack: 'Acquitter',
    ackOptions: 'Acquitter…',
    ackRepo: 'Tout acquitter pour ce dépôt',
    approve: 'Approuver',
    copyLink: 'Copier le lien',
    copyPrompt: 'Copier le prompt',
    delegate: 'Confier à Claude…',
    delegateReview: 'Confier la revue à Claude…',
    diagnose: 'Diagnostiquer avec Claude…',
    merge: 'Fusionner',
    open: 'Ouvrir',
    openAdo: 'Ouvrir dans Azure DevOps',
    openBrowser: 'Ouvrir dans le navigateur',
    openGithub: 'Ouvrir sur GitHub',
    park: 'Mettre de côté',
    parkOptions: 'Mettre de côté…',
    reactivate: 'Réactiver',
    read: 'Lu',
    rerun: 'Relancer',
    rerunCi: 'Relancer la CI',
    resume: 'Reprendre',
    snooze: 'Reporter',
    stopWatching: 'Ne plus suivre',
    stopWatchingRepo: 'Ne plus suivre ce dépôt',
    track: 'Suivre cette PR',
  },

  confirm: {
    approve: (ref: string) => `Approuver ${ref} ?`,
    merge: (ref: string, target: string) => `Fusionner ${ref} dans ${target} ?`,
    mergeButton: 'Fusionner',
    rerunCheck: (name: string, ref: string) => `Relancer ${name} sur ${ref} ?`,
    rerunCi: (ref: string) => `Relancer les contrôles en échec de ${ref} ?`,
    rerunRun: (title: string) => `Relancer ${title} ?`,
    dismissRepo: (repo: string) => `Ne plus suivre les issues de ${repo} ?`,
  },

  toast: {
    acked: (ref: string) => `${ref} acquittée`,
    ackedRepo: (repo: string) => `PR de ${repo} acquittées`,
    approved: (ref: string) => `${ref} approuvée`,
    merged: (ref: string) => `${ref} fusionnée`,
    parked: (ref: string) => `${ref} mise de côté`,
    reactivated: (ref: string) => `${ref} réactivée`,
    resumed: (ref: string) => `${ref} reprise`,
    stopped: (ref: string) => `${ref} n’est plus suivie`,
    tracked: (ref: string) => `${ref} suivie`,
    rerun: (name: string) => `${name} relancé`,
    rerunCi: 'Contrôles relancés',
    runAcked: (title: string) => `${title} acquitté`,
    runReactivated: (title: string) => `${title} réactivé`,
    issueStopped: (ref: string) => `${ref} n’est plus suivie`,
    issuesRepo: (repo: string) => `Issues de ${repo} plus suivies`,
    linkCopied: 'Lien copié',
    logCopied: 'Journal copié',
    promptCopied: 'Prompt copié',
    handoffCreated: 'Handoff créé · tu le reprends sur l’ordinateur',
    copyFailed: 'Copie impossible depuis ce navigateur.',
  },

  empty: {
    prs: 'Aucune PR suivie.',
    prsDetail: 'Les PR ouvertes avec Claude Code apparaissent ici.',
    filtered: 'Aucune PR à traiter.',
    reviews: 'Aucune revue demandée.',
    pipelines: 'Aucun pipeline récent.',
    issues: 'Aucune issue suivie.',
    noNews: 'Rien de nouveau',
  },

  filter: {
    title: 'Filtrer',
    active: 'filtres actifs',
    host: 'Hôte',
    allHosts: 'Tous les hôtes',
    repo: 'Dépôt',
    allRepos: 'Tous les dépôts',
    unread: 'Non lues seulement',
    clear: 'Effacer les filtres',
  },

  ack: {
    title: 'Acquitter',
    hasUntil: 'Jusqu’à une date',
    untilLabel: 'Jusqu’au',
    untilFooter: 'L’alerte revient ce jour-là, ou plus tôt si la PR change.',
    openFooter: 'Sans date, l’alerte revient dès que la PR change.',
    note: 'Note',
    notePlaceholder: 'Pourquoi (facultatif)',
    remind: 'Créer aussi un rappel',
    remindAt: 'Le',
    remindFooter: (repo: string) => `Le rappel va dans le groupe ${repo}.`,
    left: (n: number) => `${n} ${plural(n, 'caractère restant', 'caractères restants')}`,
  },

  park: {
    title: 'Mettre de côté',
    why: 'Pourquoi ?',
    placeholder: 'En attente d’une décision…',
    footer: 'La PR quitte « À traiter » jusqu’à ce que tu la reprennes.',
  },

  delegate: {
    title: 'Confier à Claude',
    mode: 'Mode',
    modes: { fix: 'Corriger', review: 'Relire', diagnose: 'Diagnostiquer', continue: 'Continuer' },
    computer: 'Ordinateur',
    computers: { mac: 'Mac', windows: 'PC' },
    scope: 'Portée',
    scopes: { read: 'Lecture', review: 'Revue', edit: 'Édition', push: 'Push' },
    reviewFootnote: 'Revue : poste sur la PR seulement les problèmes bloquants et majeurs, et l’approuve s’il n’y en a aucun.',
    run: 'Lancer tout seul',
    runFootnote: 'Lineup signe la note : l’ordinateur la lance à sa prochaine synchro, s’il fait confiance à la clé de Lineup.',
    sanitised: 'Le serveur nettoie le texte des PR avant de l’écrire dans la note.',
    preparing: 'Préparation du texte…',
    failed: 'Le texte n’a pas pu être préparé.',
    fieldTitle: 'Titre',
    fieldGoal: 'Objectif',
    fieldWhere: 'Où ça en est',
    fieldNext: 'Prochaines étapes',
    where: 'Dépôt',
    create: 'Créer le handoff',
    get createAndSend() {
      return `Créer et envoyer à ${assistantName()}`;
    },
    get assistantFootnote() {
      return `${assistantName()} lance aussitôt un job de code sur ce dépôt, dans la portée choisie. Son rapport arrive dans le chat.`;
    },
    footnote: 'Écrit depuis l’app, non signé : il ne s’exécute jamais seul. Tu le reprends sur l’ordinateur.',
    replaceTitle: 'Remplacer le texte modifié ?',
    replaceMessage: 'Le texte proposé pour ce choix remplace tes modifications.',
    replaceConfirm: 'Remplacer',
    replaceKeep: 'Garder mon texte',
  },

  assistant: {
    sent: (job: string) => `${assistantName()} lance le job ${job}`,
    alreadySent: (job: string) => `${assistantName()} a déjà le job ${job}`,
    createdNotSent: (reason: string) => `Handoff créé, pas envoyé à ${assistantName()} : ${reason}`,
    get needsRepo() {
      return `Ce handoff ne nomme aucun dépôt GitHub : ${assistantName()} ne peut pas le lancer.`;
    },
    jobsOff: 'Les jobs de code sont coupés sur le serveur.',
    tooLong: 'Trop long pour un job : raccourcis l’objectif ou les prochaines étapes.',
  },

  discard: {
    title: 'Abandonner les modifications ?',
    confirm: 'Abandonner',
    keep: 'Continuer la saisie',
  },

  keys: {
    with: (label: string, key: string) => `${label} (${key})`,
  },
};

/** The duration of HubCore `Formatters.duration`: "42 s", "4 min 12", "1 h 05". */
export function formatDuration(seconds: number): string {
  const total = Math.max(0, Math.floor(seconds));
  if (total < 60) return `${total} s`;
  const minutes = Math.floor(total / 60);
  const rest = total % 60;
  if (minutes < 60) return rest > 0 ? `${minutes} min ${String(rest).padStart(2, '0')}` : `${minutes} min`;
  const hours = Math.floor(minutes / 60);
  const left = minutes % 60;
  return left > 0 ? `${hours} h ${String(left).padStart(2, '0')}` : `${hours} h`;
}
