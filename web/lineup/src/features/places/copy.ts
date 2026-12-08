/**
 * The words of Lieux (the native app's `settings.places.*` and `settings.positions.*`), in
 * French and English (`shared/i18n.ts`).
 */

import { localized } from '../../shared/i18n';

/** French typography: a narrow no-break space before : ; ? ! and inside « », a no-break one before a unit. */
const NNBSP = ' ';
const NBSP = ' ';

const quoted = (text: string) => `«${NNBSP}${text}${NNBSP}»`;
const radius = (n: number) => `rayon de ${n}${NBSP}m`;
const quotedEn = (text: string) => `“${text}”`;
const radiusEn = (n: number) => `${n}${NBSP}m radius`;

const fr = {
  title: 'Lieux',
  loading: 'Chargement…',
  off: 'Les lieux ne sont pas en place sur le hub.',
  tasksOff: `Le hub n’a pas de dossier de tâches${NNBSP}: tes lieux sont là, pas leurs tâches.`,
  save: 'Enregistrer',
  edit: 'Modifier',

  positions: {
    title: 'Mes positions',
    inApp: 'Elles s’ouvrent dans l’app Lineup sur iPhone ou Mac, derrière Face ID ou Touch ID.',
    keep: 'Garder l’historique',
    keptDays: (days: number) =>
      days === 0 ? 'Dernière position seulement' : days === 1 ? '1 jour' : days === 365 || days === 366 ? '1 an' : `${days} jours`,
    confirm: `Effacer les positions plus anciennes${NNBSP}?`,
    confirmDetail: 'Le hub efface tout de suite les positions au-delà de la nouvelle durée.',
    confirmAction: 'Réduire et effacer',
  },

  origin: {
    home: (n: number) => `Ta maison, ${radius(n)}.`,
    spot: (n: number) => `Un spot de wing, ${radius(n)}.`,
    app: (n: number) => `Ajouté dans Lineup, ${radius(n)}.`,
    config: (n: number) => `Un lieu de la configuration du hub, ${radius(n)}.`,
  },
  editPlace: (name: string) => `Modifier ${quoted(name)}`,
  lost: 'Lieu introuvable',
  add: 'Ajouter un lieu',
  footer: `iOS surveille 20 lieux au plus. Maison, les spots et les lieux de la configuration du hub ne se changent pas ici${NNBSP}; on peut leur ajouter des tâches.`,
  builtin: `Intégrée à l’assistant${NNBSP}: elle se coupe, elle ne se modifie pas.`,
  whenEnter: (place: string) => `Quand j’arrive à ${place}`,
  whenExit: (place: string) => `Quand je pars de ${place}`,
  started: (title: string) => `${quoted(title)} lancée${NNBSP}: l’assistant répond dans le chat.`,

  place: {
    new: 'Nouveau lieu',
    edit: 'Modifier le lieu',
    name: 'Nom',
    latitude: 'Latitude',
    longitude: 'Longitude',
    coordinatesFooter: `En degrés décimaux, comme sur une carte${NNBSP}: 48,8566 et 2,3522 pour Paris.`,
    radius: 'Rayon',
    radiusValue: (n: number) => `${n}${NBSP}m`,
    delete: 'Supprimer le lieu',
    deleteTitle: (name: string) => `Supprimer ${quoted(name)}${NNBSP}?`,
    deleteMessage: 'Ses tâches sont supprimées avec lui.',
  },

  task: {
    add: 'Ajouter une tâche',
    new: 'Nouvelle tâche',
    edit: 'Modifier la tâche',
    kind: 'Déclencheur',
    enter: 'En arrivant',
    exit: 'En partant',
    enabled: 'Active',
    places: 'Lieux',
    allSpots: 'Tous les spots',
    placesFooter: 'La tâche part en arrivant à l’un de ces lieux, ou en en partant.',
    title: 'Titre',
    request: 'Ce que fait l’assistant',
    requestFooter: `Écris-le comme une demande à l’assistant, par exemple ${quoted('Donne-moi le vent mesuré maintenant')}.`,
    run: 'Lancer maintenant',
    runFooter: `L’assistant fait la tâche tout de suite, comme si tu venais d’arriver ou de partir, et répond dans le chat${NNBSP}: pour vérifier qu’elle marche.`,
    runStarted: `Lancée${NNBSP}: l’assistant répond dans le chat.`,
    delete: 'Supprimer la tâche',
  },

  error: {
    nameTaken: 'Un lieu porte déjà ce nom. Choisis-en un autre.',
    tooMany: `20 lieux au plus${NNBSP}: supprimes-en un d’abord.`,
    readOnly: `Ce lieu vient de la configuration du hub${NNBSP}: il ne se change pas ici.`,
    disabled: `Le hub ne lance aucune tâche${NNBSP}: rien ne te parviendrait.`,
    storage: 'Le hub n’a pas pu garder le changement. Réessaie.',
    invalid: 'Le hub a refusé cette valeur.',
    coordinates: 'Latitude entre -90 et 90, longitude entre -180 et 180.',
  },
};

const en: typeof fr = {
  title: 'Places',
  loading: 'Loading…',
  off: 'Places aren’t set up on the hub.',
  tasksOff: 'The hub has no tasks folder: your places are here, not their tasks.',
  save: 'Save',
  edit: 'Edit',

  positions: {
    title: 'My positions',
    inApp: 'They open in the Lineup app on iPhone or Mac, behind Face ID or Touch ID.',
    keep: 'Keep the history',
    keptDays: (days: number) =>
      days === 0 ? 'Last position only' : days === 1 ? '1 day' : days === 365 || days === 366 ? '1 year' : `${days} days`,
    confirm: 'Erase older positions?',
    confirmDetail: 'The hub erases the positions beyond the new duration right away.',
    confirmAction: 'Shorten and erase',
  },

  origin: {
    home: (n: number) => `Your home, ${radiusEn(n)}.`,
    spot: (n: number) => `A wing spot, ${radiusEn(n)}.`,
    app: (n: number) => `Added in Lineup, ${radiusEn(n)}.`,
    config: (n: number) => `A place from the hub’s configuration, ${radiusEn(n)}.`,
  },
  editPlace: (name: string) => `Edit ${quotedEn(name)}`,
  lost: 'Place not found',
  add: 'Add a place',
  footer: 'iOS watches 20 places at most. Home, the spots and the places from the hub’s configuration can’t be changed here; you can add tasks to them.',
  builtin: 'Built into the assistant: it can be turned off, not edited.',
  whenEnter: (place: string) => `When I arrive at ${place}`,
  whenExit: (place: string) => `When I leave ${place}`,
  started: (title: string) => `${quotedEn(title)} started: the assistant replies in the chat.`,

  place: {
    new: 'New place',
    edit: 'Edit the place',
    name: 'Name',
    latitude: 'Latitude',
    longitude: 'Longitude',
    coordinatesFooter: 'In decimal degrees, as on a map: 48.8566 and 2.3522 for Paris.',
    radius: 'Radius',
    radiusValue: (n: number) => `${n}${NBSP}m`,
    delete: 'Delete the place',
    deleteTitle: (name: string) => `Delete ${quotedEn(name)}?`,
    deleteMessage: 'Its tasks are deleted with it.',
  },

  task: {
    add: 'Add a task',
    new: 'New task',
    edit: 'Edit the task',
    kind: 'Trigger',
    enter: 'On arriving',
    exit: 'On leaving',
    enabled: 'Active',
    places: 'Places',
    allSpots: 'All spots',
    placesFooter: 'The task runs on arriving at one of these places, or on leaving it.',
    title: 'Title',
    request: 'What the assistant does',
    requestFooter: `Write it as a request to the assistant, for example ${quotedEn('Give me the wind measured now')}.`,
    run: 'Run now',
    runFooter: 'The assistant does the task right away, as if you had just arrived or left, and replies in the chat: to check it works.',
    runStarted: 'Started: the assistant replies in the chat.',
    delete: 'Delete the task',
  },

  error: {
    nameTaken: 'A place already has this name. Choose another one.',
    tooMany: '20 places at most: delete one first.',
    readOnly: 'This place comes from the hub’s configuration: it can’t be changed here.',
    disabled: 'The hub runs no tasks: nothing would reach you.',
    storage: 'The hub couldn’t keep the change. Try again.',
    invalid: 'The hub refused this value.',
    coordinates: 'Latitude between -90 and 90, longitude between -180 and 180.',
  },
};

export const placesCopy = localized({ fr, en });

// One part each, for the dialogs that only read it: a module-level `placesCopy.x` would keep the
// language of the first read.
export const placeCopy = localized({ fr: fr.place, en: en.place });
export const taskCopy = localized({ fr: fr.task, en: en.task });
