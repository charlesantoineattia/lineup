/**
 * The words of Savoir (the knowledge map), from the native app's `Knowledge.xcstrings`
 * (DESIGN §7.12). ` ` is the narrow no-break space of French typography, ` ` the
 * no-break space between a number and its word.
 */

import { assistantName } from '../../shared/assistant';

const plural = (n: number, one: string, other: string) => (Math.abs(n) < 2 ? one : other);
const count = (n: number, one: string, other: string) => `${n} ${plural(n, one, other)}`;

export const knowledgeCopy = {
  title: 'Savoir',

  count: {
    notes: (n: number) => count(n, 'fiche', 'fiches'),
    groups: (n: number) => count(n, 'groupe', 'groupes'),
    links: (n: number) => count(n, 'lien', 'liens'),
    similar: (n: number) => count(n, 'proche', 'proches'),
  },
  /** "262 fiches · 11 groupes". */
  summary: (notes: number, groups: number) =>
    `${knowledgeCopy.count.notes(notes)} · ${knowledgeCopy.count.groups(groups)}`,

  type: {
    project: 'Projet',
    feedback: 'Retour',
    fact: 'Fait',
    reference: 'Référence',
    decision: 'Décision',
    howto: 'Mode d’emploi',
    event: 'Événement',
    person: 'Personne',
    user: 'Profil',
    other: 'Autres',
    unknown: 'Fiche',
  },

  root: {
    get assistant() {
      return assistantName();
    },
    knowledge: 'Connaissances',
    memory: 'Mémoire globale',
    'memory-repos': 'Dépôts',
    'memory-folders': 'Dossiers',
    unknown: 'Autres',
  },

  view: {
    label: 'Présentation',
    map: 'Carte',
    list: 'Liste',
  },

  color: {
    label: 'Couleur',
    group: 'Groupe',
    type: 'Type',
    space: 'Espace',
    age: 'Âge',
    ungrouped: 'Sans groupe',
    otherGroups: 'Autres groupes',
    age30: 'Moins d’un mois',
    age180: 'Moins de six mois',
    age365: 'Moins d’un an',
    ageOlder: 'Plus d’un an',
    ageUnknown: 'Sans date',
  },

  linksMode: {
    label: 'Liens affichés',
    links: 'Liens',
    linksSimilar: 'Liens et proches',
  },

  map: {
    label: (notes: string, groups: string) => `Carte, ${notes}, ${groups}.`,
    selected: (title: string) => `Fiche sélectionnée : ${title}.`,
    hint: 'Glisse pour tourner, molette ou pincement pour zoomer, Alt + glisser pour déplacer. Flèches pour tourner, Maj + flèches pour déplacer, + et − pour zoomer.',
    overview: 'Vue d’ensemble',
    zoomIn: 'Zoom avant',
    zoomOut: 'Zoom arrière',
    fullScreen: 'Plein écran',
    fullScreenExit: 'Quitter le plein écran',
    switchToList: 'Passer à la liste',
  },

  groups: {
    title: 'Groupes',
    mode: 'Regrouper',
    byTopic: 'Par sujet',
    bySource: 'Par source',
    empty: 'Aucun groupe pour l’instant.',
    hint: 'Montre ce groupe sur la carte',
    sourceHint: 'Garde seulement cette source sur la carte',
    sourceHintSelected: 'Remet toutes les sources sur la carte',
    subgroupHint: 'Montre ce groupe dans cette source sur la carte',
    showAll: (n: number) => `Tout voir (${n})`,
    showLess: 'Voir moins',
    groupA11y: (label: string, n: number) => `${label.replace(/ · /g, ', ')}, ${knowledgeCopy.count.notes(n)}`,
    /** "Dépôts, widgets, 41 fiches, 3 groupes". */
    sourceA11y: (name: string, n: number, groups: number) =>
      `${name.replace(/ › /g, ', ')}, ${knowledgeCopy.count.notes(n)}, ${knowledgeCopy.count.groups(groups)}`,
  },

  filter: {
    title: 'Filtres',
    active: (n: number) => `Filtres, ${n} ${plural(n, 'actif', 'actifs')}`,
    space: 'Espace',
    type: 'Type',
    folder: 'Dossier',
    topics: 'Sujets',
    expired: 'Afficher les fiches expirées',
    reset: 'Réinitialiser',
  },

  sort: {
    label: 'Trier',
    byGroup: 'Par groupe',
    byFolder: 'Par dossier',
    byType: 'Par type',
    mostLinked: 'Les plus liées',
    newest: 'Les plus récentes',
  },

  section: {
    all: 'Toutes les fiches',
    ungrouped: 'Sans groupe',
  },

  search: {
    prompt: 'Filtrer les fiches',
    label: 'Rechercher dans Savoir',
    titles: 'Fiches',
    inText: 'Dans le texte',
    none: (query: string) => `Rien pour « ${query} ».`,
    includeExpired: 'Chercher aussi dans les fiches expirées',
    offline: 'Recherche dans le texte indisponible hors ligne.',
    failed: 'Recherche dans le texte indisponible pour l’instant.',
    showOnMap: 'Voir sur la carte',
    clear: 'Effacer la recherche',
  },

  fiche: {
    close: 'Fermer la fiche',
    back: 'Fiche précédente',
    forward: 'Fiche suivante',
    created: (day: string) => `Créée le ${day}`,
    validUntil: (day: string) => `Valable jusqu’au ${day}`,
    expiredSince: (day: string) => `Expirée depuis le ${day}`,
    trust: {
      user: 'Écrite par toi',
      agent: 'Écrite par un agent',
      'third-party': 'Source externe',
    },
    source: {
      session: 'session',
      pr: (ref: string) => `PR ${ref}`,
      curator: 'curation',
      mail: 'mail',
      web: 'web',
    },
    links: (n: number) => `Liens (${n})`,
    similar: (n: number) => `Proches (${n})`,
    sameTopic: 'Même sujet',
    missing: (n: number) => `${n} ${plural(n, 'fiche citée manquante', 'fiches citées manquantes')}`,
    missingLink: 'Fiche manquante',
    filterHint: 'Filtre la carte',
    externalLinks: 'Contenu externe : les liens sont désactivés.',
    truncated: 'La fin de cette fiche est trop longue pour l’app.',
    unavailable: 'Le texte de cette fiche n’est pas disponible pour l’instant.',
    notOpened: 'Cette fiche n’a pas encore été ouverte sur cet appareil.',
    loading: 'Chargement de la fiche',
  },

  relation: {
    cites: 'cite',
    citedBy: 'citée par',
    both: 'liens dans les deux sens',
  },

  closeness: {
    veryClose: 'Très proche',
    close: 'Proche',
    near: 'Voisine',
  },

  action: {
    center: 'Centrer sur la carte',
    neighbours: 'Voir ses proches',
    copyName: 'Copier le nom',
    copyLink: 'Copier le lien',
    copyCommand: 'Copier la commande',
  },

  copied: {
    name: 'Nom copié',
    link: 'Lien copié',
    command: 'Commande copiée',
  },

  row: {
    created: (day: string) => `créée le ${day}`,
    expired: 'expirée',
  },

  state: {
    preparing: 'Préparation de la carte…',
    building: 'La carte se calcule. Les fiches sont déjà dans la liste.',
    disabled: 'La base de connaissances n’est pas activée sur le serveur.',
    empty: 'Aucune fiche pour l’instant.',
    gone: 'Introuvable : cette fiche a été renommée ou supprimée.',
    noMatch: 'Aucune fiche ne correspond.',
    resetFilters: 'Réinitialiser les filtres',
    unavailable: 'Savoir indisponible',
    updated: (n: number) =>
      n > 0
        ? `Carte mise à jour · ${n} ${plural(n, 'nouvelle fiche', 'nouvelles fiches')}`
        : 'Carte mise à jour',
  },
};

export type TypeWordKey = keyof typeof knowledgeCopy.type;
