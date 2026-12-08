/** The words of Lieux (the native app's `settings.places.*` and `settings.positions.*`). */

/** French typography: a narrow no-break space before : ; ? ! and inside « », a no-break one before a unit. */
const NNBSP = ' ';
const NBSP = ' ';

const quoted = (text: string) => `«${NNBSP}${text}${NNBSP}»`;
const radius = (n: number) => `rayon de ${n}${NBSP}m`;

export const placesCopy = {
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
