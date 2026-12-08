/** The words of the Journal alimentaire (the native `Meals` and `Core` tables), in French and English. */

import { assistantName, assistantPossessive, ofAssistant } from '../../shared/assistant';
import { localized, pluralEn, pluralFr } from '../../shared/i18n';

const NBSP = ' ';
const NNBSP = ' ';

const fr = {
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
    recipe: (portions: string, n: number) => `Recette · ${portions} ${pluralFr(n,'portion', 'portions')}`,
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

const meals = (n: number) => `${n} ${pluralEn(n, 'meal', 'meals')}`;

const en: typeof fr = {
  title: 'Food journal',
  loading: 'Loading the journal',

  day: {
    today: 'Today',
    yesterday: 'Yesterday',
    previous: 'Previous day',
    next: 'Next day',
    backToToday: 'Back to today',
    calendar: 'Calendar',
  },

  calendar: {
    previousMonth: 'Previous month',
    nextMonth: 'Next month',
    hasMeals: 'Meals noted',
  },

  moment: {
    label: 'Moment',
    breakfast: 'Breakfast',
    lunch: 'Lunch',
    snack: 'Snack',
    aperitif: 'Aperitif',
    dinner: 'Dinner',
  },

  unit: {
    g: (value: string) => `${value}${NBSP}g`,
    kcal: (value: string) => `${value}${NBSP}kcal`,
    gShort: 'g',
    kcalShort: 'kcal',
    proteinShort: 'g protein',
  },

  band: {
    g: (low: string, high: string) => `${low} to ${high}${NBSP}g`,
    kcal: (low: string, high: string) => `${low} to ${high}${NBSP}kcal`,
  },

  gauge: {
    under: 'below target',
    within: 'on target',
    over: 'above',
    spoken: (title: string, value: string, state: string, band: string) => `${title}, ${value}, ${state} (target ${band})`,
  },

  totals: {
    protein: 'Protein',
    energy: 'Energy',
    fat: (value: string) => `F ${value}${NBSP}g`,
    carbs: (value: string) => `C ${value}${NBSP}g`,
    fatSpoken: (value: string) => `Fat: ${value} grams`,
    carbsSpoken: (value: string) => `Carbs: ${value} grams`,
  },

  status: {
    all: (n: number) => `Estimated by ${assistantName()}, ${meals(n)}.`,
    get none() {
      return `${assistantName()} hasn’t estimated anything yet.`;
    },
    partial: (byAssistant: number, total: number) => `${assistantName()} estimated ${byAssistant} of ${meals(total)}.`,
    mixed: (byAssistant: number, total: number, byYou: number) =>
      `${assistantName()} estimated ${byAssistant} of ${meals(total)}, you ${byYou}.`,
    user: (byYou: number, total: number) => `Your figures for ${byYou} of ${meals(total)}.`,
  },

  action: {
    photo: 'Meal photo',
    write: 'Note without a photo',
    actions: 'Meal actions',
    edit: 'Edit',
    correct: 'Correct the estimate…',
    reestimate: 'Estimate again',
    openPhoto: 'Meal photo',
    delete: 'Delete',
  },

  empty: {
    get today() {
      return `A photo is enough: ${assistantName()} takes care of the rest.`;
    },
    other: 'Nothing noted that day.',
  },

  card: {
    photo: 'Meal photo',
    photoHint: 'Open the photo full screen.',
    recipe: (portions: string, n: number) => `Recipe · ${portions} ${pluralEn(n, 'portion', 'portions')}`,
    recipeOpen: (title: string) => `Open the recipe ${title}`,
  },

  estimate: {
    get title() {
      return `${assistantPossessive()} estimate`;
    },
    byUser: 'Your correction',
    running: 'Estimating…',
    unavailable: 'Estimate unavailable',
    failedKept: 'The new estimate failed: previous figures.',
    retry: 'Try again',
    get asked() {
      return `Estimate asked of ${assistantName()}.`;
    },
    disabled: 'Automatic estimates are turned off on the server.',
  },

  advice: {
    get title() {
      return `${assistantPossessive()} advice`;
    },
    balanced: 'Balanced day',
    unbalanced: 'Day to rebalance',
    get suggestions() {
      return `${assistantPossessive()} suggestions`;
    },
    get running() {
      return `${assistantName()} is looking at your day…`;
    },
    get updating() {
      return `${assistantName()} is updating the advice…`;
    },
    stale: 'Your meals have changed since this advice.',
    at: (time: string) => `Advice from ${time}`,
    get ask() {
      return `Ask for ${assistantPossessive()} advice`;
    },
    again: 'Ask again',
    noMeals: 'No meals noted that day.',
  },

  previous: {
    title: 'Previous days',
    strip: 'Protein over 7 days',
    empty: 'Nothing in the 30 days before.',
    row: (count: number, protein: string, kcal: string) =>
      `${meals(count)} · ${protein}${NBSP}g protein · ${kcal}${NBSP}kcal`,
    rowStates: (protein: string, energy: string) => `Protein ${protein}, energy ${energy}`,
    stripDay: (grams: string, state: string) => `${grams} of protein, ${state}`,
    stripEmpty: 'Nothing noted',
    stripLabel: (day: string, value: string) => `${day}, ${value}`,
  },

  sheet: {
    titleNew: 'New meal',
    titleDay: (day: string) => `Meal · ${day}`,
    titleEdit: 'Edit the meal',
    time: 'Time',
    moment: 'Moment',
    text: 'Meal description',
    placeholder: 'A few words (optional with a photo)',
    count: (n: number) => `${n} / 1000`,
    footnote: 'Dessert goes with lunch or dinner.',
    validation: 'A photo or a few words, at least.',
    photoAdd: 'Add a photo',
    photoChoose: 'Choose a photo',
    photoHint: 'Or paste an image, or drop it here.',
    photoPreparing: 'Preparing the photo…',
    photoReplace: 'Change the photo',
    photoRemove: 'Remove the photo',
    photoUnreadable: 'This image can’t be read. Try a JPEG or PNG photo.',
    cancel: 'Cancel',
    save: 'Save',
    discardTitle: 'Discard this meal?',
    discardConfirm: 'Discard',
    discardKeep: 'Keep editing',
  },

  correct: {
    title: 'Correct the estimate',
    protein: 'Protein',
    kcal: 'Energy',
    fat: 'Fat',
    carbs: 'Carbs',
    comment: 'Comment',
    optional: 'Optional',
    get footer() {
      return `Your figures replace ${assistantPossessive()} for this meal.`;
    },
    required: 'Protein and energy, at least.',
    range: (max: string) => `Between 0 and ${max}.`,
    cancel: 'Cancel',
    save: 'Save',
  },

  viewer: {
    title: 'Meal photo',
    close: 'Close',
    zoomIn: 'Zoom in',
    zoomOut: 'Zoom out',
  },

  toast: {
    deleted: 'Meal deleted',
    undo: 'Undo',
  },
};

export const mealsCopy = localized({ fr, en });
