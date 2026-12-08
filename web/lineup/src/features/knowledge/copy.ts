/**
 * The words of Savoir (the knowledge map), from the native app's `Knowledge.xcstrings`
 * (DESIGN §7.12). ` ` is the narrow no-break space of French typography, ` ` the
 * no-break space between a number and its word.
 */

import { assistantName } from '../../shared/assistant';
import { localized, pluralEn, pluralFr } from '../../shared/i18n';

const count = (n: number, one: string, other: string) => `${n} ${pluralFr(n,one, other)}`;

const countEn = (n: number, one: string, other: string) => `${n} ${pluralEn(n, one, other)}`;

const fr = {
  title: 'Savoir',

  count: {
    notes: (n: number) => count(n, 'fiche', 'fiches'),
    groups: (n: number) => count(n, 'groupe', 'groupes'),
    links: (n: number) => count(n, 'lien', 'liens'),
    similar: (n: number) => count(n, 'proche', 'proches'),
  },
  /** "262 fiches · 11 groupes". */
  summary: (notes: number, groups: number) =>
    `${fr.count.notes(notes)} · ${fr.count.groups(groups)}`,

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
    groupA11y: (label: string, n: number) => `${label.replace(/ · /g, ', ')}, ${fr.count.notes(n)}`,
    /** "Dépôts, widgets, 41 fiches, 3 groupes". */
    sourceA11y: (name: string, n: number, groups: number) =>
      `${name.replace(/ › /g, ', ')}, ${fr.count.notes(n)}, ${fr.count.groups(groups)}`,
  },

  filter: {
    title: 'Filtres',
    active: (n: number) => `Filtres, ${n} ${pluralFr(n,'actif', 'actifs')}`,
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
    missing: (n: number) => `${n} ${pluralFr(n,'fiche citée manquante', 'fiches citées manquantes')}`,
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
        ? `Carte mise à jour · ${n} ${pluralFr(n,'nouvelle fiche', 'nouvelles fiches')}`
        : 'Carte mise à jour',
  },
};

const en: typeof fr = {
  title: 'Knowledge',

  count: {
    notes: (n: number) => countEn(n, 'note', 'notes'),
    groups: (n: number) => countEn(n, 'group', 'groups'),
    links: (n: number) => countEn(n, 'link', 'links'),
    similar: (n: number) => countEn(n, 'similar', 'similar'),
  },
  summary: (notes: number, groups: number) => `${en.count.notes(notes)} · ${en.count.groups(groups)}`,

  type: {
    project: 'Project',
    feedback: 'Feedback',
    fact: 'Fact',
    reference: 'Reference',
    decision: 'Decision',
    howto: 'How-to',
    event: 'Event',
    person: 'Person',
    user: 'Profile',
    other: 'Other',
    unknown: 'Note',
  },

  root: {
    get assistant() {
      return assistantName();
    },
    knowledge: 'Knowledge',
    memory: 'Global memory',
    'memory-repos': 'Repos',
    'memory-folders': 'Folders',
    unknown: 'Other',
  },

  view: {
    label: 'Layout',
    map: 'Map',
    list: 'List',
  },

  color: {
    label: 'Colour',
    group: 'Group',
    type: 'Type',
    space: 'Space',
    age: 'Age',
    ungrouped: 'No group',
    otherGroups: 'Other groups',
    age30: 'Less than a month',
    age180: 'Less than six months',
    age365: 'Less than a year',
    ageOlder: 'Over a year',
    ageUnknown: 'No date',
  },

  linksMode: {
    label: 'Links shown',
    links: 'Links',
    linksSimilar: 'Links and similar',
  },

  map: {
    label: (notes: string, groups: string) => `Map, ${notes}, ${groups}.`,
    selected: (title: string) => `Selected note: ${title}.`,
    hint: 'Drag to turn, wheel or pinch to zoom, Alt + drag to move. Arrows to turn, Shift + arrows to move, + and − to zoom.',
    overview: 'Overview',
    zoomIn: 'Zoom in',
    zoomOut: 'Zoom out',
    fullScreen: 'Full screen',
    fullScreenExit: 'Exit full screen',
    switchToList: 'Switch to the list',
  },

  groups: {
    title: 'Groups',
    mode: 'Group',
    byTopic: 'By topic',
    bySource: 'By source',
    empty: 'No group yet.',
    hint: 'Shows this group on the map',
    sourceHint: 'Keeps only this source on the map',
    sourceHintSelected: 'Puts every source back on the map',
    subgroupHint: 'Shows this group in this source on the map',
    showAll: (n: number) => `Show all (${n})`,
    showLess: 'Show less',
    groupA11y: (label: string, n: number) => `${label.replace(/ · /g, ', ')}, ${en.count.notes(n)}`,
    sourceA11y: (name: string, n: number, groups: number) =>
      `${name.replace(/ › /g, ', ')}, ${en.count.notes(n)}, ${en.count.groups(groups)}`,
  },

  filter: {
    title: 'Filters',
    active: (n: number) => `Filters, ${n} active`,
    space: 'Space',
    type: 'Type',
    folder: 'Folder',
    topics: 'Topics',
    expired: 'Show expired notes',
    reset: 'Reset',
  },

  sort: {
    label: 'Sort',
    byGroup: 'By group',
    byFolder: 'By folder',
    byType: 'By type',
    mostLinked: 'Most linked',
    newest: 'Newest',
  },

  section: {
    all: 'All notes',
    ungrouped: 'No group',
  },

  search: {
    prompt: 'Filter the notes',
    label: 'Search Knowledge',
    titles: 'Notes',
    inText: 'In the text',
    none: (query: string) => `Nothing for “${query}”.`,
    includeExpired: 'Search the expired notes too',
    offline: 'Text search is unavailable offline.',
    failed: 'Text search is unavailable for now.',
    showOnMap: 'Show on the map',
    clear: 'Clear the search',
  },

  fiche: {
    close: 'Close the note',
    back: 'Previous note',
    forward: 'Next note',
    created: (day: string) => `Created on ${day}`,
    validUntil: (day: string) => `Valid until ${day}`,
    expiredSince: (day: string) => `Expired since ${day}`,
    trust: {
      user: 'Written by you',
      agent: 'Written by an agent',
      'third-party': 'External source',
    },
    source: {
      session: 'session',
      pr: (ref: string) => `PR ${ref}`,
      curator: 'curation',
      mail: 'mail',
      web: 'web',
    },
    links: (n: number) => `Links (${n})`,
    similar: (n: number) => `Similar (${n})`,
    sameTopic: 'Same topic',
    missing: (n: number) => countEn(n, 'missing cited note', 'missing cited notes'),
    missingLink: 'Missing note',
    filterHint: 'Filters the map',
    externalLinks: 'External content: links are turned off.',
    truncated: 'The end of this note is too long for the app.',
    unavailable: 'This note’s text isn’t available for now.',
    notOpened: 'This note hasn’t been opened on this device yet.',
    loading: 'Loading the note',
  },

  relation: {
    cites: 'cites',
    citedBy: 'cited by',
    both: 'links both ways',
  },

  closeness: {
    veryClose: 'Very close',
    close: 'Close',
    near: 'Nearby',
  },

  action: {
    center: 'Centre on the map',
    neighbours: 'Show its neighbours',
    copyName: 'Copy the name',
    copyLink: 'Copy the link',
    copyCommand: 'Copy the command',
  },

  copied: {
    name: 'Name copied',
    link: 'Link copied',
    command: 'Command copied',
  },

  row: {
    created: (day: string) => `created on ${day}`,
    expired: 'expired',
  },

  state: {
    preparing: 'Preparing the map…',
    building: 'The map is being computed. The notes are already in the list.',
    disabled: 'The knowledge base isn’t turned on on the server.',
    empty: 'No note yet.',
    gone: 'Not found: this note was renamed or deleted.',
    noMatch: 'No note matches.',
    resetFilters: 'Reset the filters',
    unavailable: 'Knowledge unavailable',
    updated: (n: number) => (n > 0 ? `Map updated · ${countEn(n, 'new note', 'new notes')}` : 'Map updated'),
  },
};

export const knowledgeCopy = localized({ fr, en });

export type TypeWordKey = keyof typeof knowledgeCopy.type;
