/** The words of the Journal alimentaire (the native `Meals` and `Core` tables). */

import { assistantName, ofAssistant } from '../../shared/assistant';

const NBSP = ' ';
const NNBSP = ' ';

const plural = (n: number, one: string, other: string) => (Math.abs(n) < 2 ? one : other);

export const mealsCopy = {
  title: 'Journal alimentaire',
  loading: 'Chargement du journal',

  day: {
    today: 'Aujourd’hui',
    yesterday: 'Hier',
    previous: 'Jour précédent',
    next: 'Jour suivant',
    backToToday: 'Revenir à aujourd’hui',
    calendar: 'Calendrier',
  },

  calendar: {
    previousMonth: 'Mois précédent',
    nextMonth: 'Mois suivant',
    hasMeals: 'Repas notés',
  },

  moment: {
    label: 'Moment',
    breakfast: 'Petit-déjeuner',
    lunch: 'Déjeuner',
    snack: 'Collation',
    aperitif: 'Apéro',
    dinner: 'Dîner',
  },

  unit: {
    g: (value: string) => `${value}${NBSP}g`,
    kcal: (value: string) => `${value}${NBSP}kcal`,
    gShort: 'g',
    kcalShort: 'kcal',
    proteinShort: 'g prot',
  },

  band: {
    g: (low: string, high: string) => `${low} à ${high}${NBSP}g`,
    kcal: (low: string, high: string) => `${low} à ${high}${NBSP}kcal`,
  },

  gauge: {
    under: 'sous la cible',
    within: 'dans la cible',
    over: 'au-dessus',
    spoken: (title: string, value: string, state: string, band: string) => `${title}, ${value}, ${state} (cible ${band})`,
  },

  totals: {
    protein: 'Protéines',
    energy: 'Énergie',
    fat: (value: string) => `L ${value}${NBSP}g`,
    carbs: (value: string) => `G ${value}${NBSP}g`,
    fatSpoken: (value: string) => `Lipides${NNBSP}: ${value} grammes`,
    carbsSpoken: (value: string) => `Glucides${NNBSP}: ${value} grammes`,
  },

  status: {
    all: (n: number) => `Estimé par ${assistantName()}, ${n} repas.`,
    get none() {
      return `${assistantName()} n’a encore rien estimé.`;
    },
    partial: (byAssistant: number, meals: number) => `${assistantName()} a estimé ${byAssistant} repas sur ${meals}.`,
    mixed: (byAssistant: number, meals: number, byYou: number) => `${assistantName()} a estimé ${byAssistant} repas sur ${meals}, toi ${byYou}.`,
    user: (byYou: number, meals: number) => `Tes chiffres pour ${byYou} repas sur ${meals}.`,
  },

  action: {
    photo: 'Photo du repas',
    write: 'Noter sans photo',
    actions: 'Actions du repas',
    edit: 'Modifier',
    correct: 'Corriger l’estimation…',
    reestimate: 'Relancer l’estimation',
    openPhoto: 'Photo du repas',
    delete: 'Supprimer',
  },

  empty: {
    get today() {
      return `Une photo suffit${NNBSP}: ${assistantName()} s’occupe du reste.`;
    },
    other: 'Rien de noté ce jour-là.',
  },

  card: {
    photo: 'Photo du repas',
    photoHint: 'Ouvre la photo en plein écran.',
    recipe: (portions: string, n: number) => `Recette · ${portions} ${plural(n, 'portion', 'portions')}`,
    recipeOpen: (title: string) => `Ouvrir la recette ${title}`,
  },

  estimate: {
    get title() {
      return `Estimation ${ofAssistant()}`;
    },
    byUser: 'Ta correction',
    running: 'Estimation en cours…',
    unavailable: 'Estimation indisponible',
    failedKept: `La nouvelle estimation a échoué${NNBSP}: chiffres précédents.`,
    retry: 'Réessayer',
    get asked() {
      return `Estimation demandée à ${assistantName()}.`;
    },
    disabled: 'Les estimations automatiques sont désactivées sur le serveur.',
  },

  advice: {
    get title() {
      return `Avis ${ofAssistant()}`;
    },
    balanced: 'Journée équilibrée',
    unbalanced: 'Journée à rééquilibrer',
    get suggestions() {
      return `Suggestions ${ofAssistant()}`;
    },
    get running() {
      return `${assistantName()} regarde ta journée…`;
    },
    get updating() {
      return `${assistantName()} met à jour son avis…`;
    },
    stale: 'Tes repas ont changé depuis cet avis.',
    at: (time: string) => `Avis de ${time}`,
    get ask() {
      return `Demander l’avis ${ofAssistant()}`;
    },
    again: 'Redemander',
    noMeals: 'Aucun repas noté ce jour-là.',
  },

  previous: {
    title: 'Jours précédents',
    strip: 'Protéines sur 7 jours',
    empty: 'Rien sur les 30 jours d’avant.',
    row: (meals: number, protein: string, kcal: string) =>
      `${meals} repas · ${protein}${NBSP}g prot · ${kcal}${NBSP}kcal`,
    rowStates: (protein: string, energy: string) => `Protéines ${protein}, énergie ${energy}`,
    stripDay: (grams: string, state: string) => `${grams} de protéines, ${state}`,
    stripEmpty: 'Rien de noté',
    stripLabel: (day: string, value: string) => `${day}, ${value}`,
  },

  sheet: {
    titleNew: 'Nouveau repas',
    titleDay: (day: string) => `Repas · ${day}`,
    titleEdit: 'Modifier le repas',
    time: 'Heure',
    moment: 'Moment',
    text: 'Description du repas',
    placeholder: 'Quelques mots (facultatif avec une photo)',
    count: (n: number) => `${n} / 1000`,
    footnote: 'Le dessert se note avec le déjeuner ou le dîner.',
    validation: 'Une photo ou quelques mots, au moins.',
    photoAdd: 'Ajouter une photo',
    photoChoose: 'Choisir une photo',
    photoHint: 'Ou colle une image, ou dépose-la ici.',
    photoPreparing: 'Préparation de la photo…',
    photoReplace: 'Changer la photo',
    photoRemove: 'Retirer la photo',
    photoUnreadable: 'Cette image ne se lit pas. Essaie une photo JPEG ou PNG.',
    cancel: 'Annuler',
    save: 'Enregistrer',
    discardTitle: `Abandonner ce repas${NNBSP}?`,
    discardConfirm: 'Abandonner',
    discardKeep: 'Continuer la saisie',
  },

  correct: {
    title: 'Corriger l’estimation',
    protein: 'Protéines',
    kcal: 'Énergie',
    fat: 'Lipides',
    carbs: 'Glucides',
    comment: 'Commentaire',
    optional: 'Facultatif',
    get footer() {
      return `Tes chiffres remplacent ceux ${ofAssistant()} pour ce repas.`;
    },
    required: 'Protéines et énergie, au moins.',
    range: (max: string) => `Entre 0 et ${max}.`,
    cancel: 'Annuler',
    save: 'Enregistrer',
  },

  viewer: {
    title: 'Photo du repas',
    close: 'Fermer',
    zoomIn: 'Agrandir',
    zoomOut: 'Réduire',
  },

  toast: {
    deleted: 'Repas supprimé',
    undo: 'Annuler',
  },
};
