---
source: docs/app-store.md
source-sha256: d2828c61de8c60eef7ee7e0e65d9198fca3bf263aa8910b51e3082a711a0d67a
---

# Publier Lineup sur l'App Store

La liste de contrôle de qui soumet Lineup (l'app iPhone et Mac de [apple/](../../apple)) à
l'App Store : ce qui a été vérifié face aux règles d'Apple, les textes et les réponses à
coller dans App Store Connect, les captures d'écran, et les étapes, dans l'ordre. L'identité
du build et les workflows Xcode Cloud sont dans
[apple/AppStore/RELEASE.md](../../apple/AppStore/RELEASE.md).

Les textes de la fiche ci-dessous sont des copies des fichiers de
[apple/AppStore/metadata](../../apple/AppStore/metadata), que la CI vérifie face aux limites
d'Apple (`python3 apple/AppStore/check_metadata.py --release`) ; un test garde les deux
identiques.

## Avant de soumettre

Ce que seul l'éditeur peut faire, hors du dépôt :

- [ ] **Xcode Cloud, le workflow App Store** : ses actions d'archive (`Lineup-iOS`, et
  `Lineup-macOS` pour le Mac) utilisent la distribution **« TestFlight and App Store »**. Un
  build archivé en « TestFlight (Internal Testing Only) » ne peut jamais être soumis à la
  revue.
- [ ] **Xcode Cloud, l'environnement** : `LINEUP_BUNDLE_ID`, `LINEUP_APP_GROUP`,
  `LINEUP_KEYCHAIN_SERVICE`, `LINEUP_ID_PREFIX` et `LINEUP_TEAM_ID` renseignés
  ([RELEASE.md](../../apple/AppStore/RELEASE.md#the-builds-identity)), et
  **`LINEUP_ASSISTANT_NAME` vide ou absent** : renseigné, il devient un nom Siri de l'app
  (`INAlternativeAppNames`) pour tous ceux qui installent le build de l'App Store, et met ce
  nom dans le binaire. Le nom de l'assistant vient du hub de chaque utilisateur, jamais du
  build. `ci_post_clone.sh` prévient quand il est renseigné.
- [ ] **Le site redéployé** une fois cette page, [privacy.md](privacy.md) et
  [support.md](support.md) fusionnées ([site.md](../site.md#deploying-it)), pour que
  `https://lineup-agent.tech/docs/privacy/`, `/docs/support/` et leurs jumelles `/fr/docs/`
  répondent : la revue d'Apple les ouvre.
- [ ] **L'app en anglais** : la fiche sort en français et en anglais une fois l'interface
  anglaise fusionnée, avec des captures anglaises prises dessus.
- [ ] **Un hub de test, facultatif mais conseillé** : les notes de revue proposent à Apple un
  hub réel sur demande. Gardez-en un prêt, avec des données fictives et un code
  d'appairage que vous pouvez créer le jour même (jamais votre propre hub).
- [ ] **Le statut de professionnel dans l'UE** (Digital Services Act), dans App Store Connect
  › Business : sans lui, l'app n'est pas distribuée dans l'Union européenne. L'adresse et le
  contact d'un professionnel s'affichent sur la fiche.
- [ ] **Les notifications, la seule décision ouverte** : tous les textes d'ici supposent
  qu'aucun relais de notifications ne tourne pour l'app publiée, donc le build de l'App Store
  ne reçoit aucune notification d'un hub et rien n'est collecté. Allumer un relais change ces
  quatre éléments, ensemble et rien d'autre : la section « Notifications » de
  [privacy.md](privacy.md#notifications) et de sa version anglaise ; la réponse « App
  Privacy » plus bas, qui devient Identifiants › Identifiant de l'appareil, non lié à
  l'utilisateur, pas utilisé pour le suivi, pour le fonctionnement de l'app ; et
  `NSPrivacyCollectedDataTypes` dans `apple/App/Shared/Resources/PrivacyInfo.xcprivacy`
  ([privacy-labels.md](../../apple/AppStore/privacy-labels.md) donne le détail). La page
  d'assistance, les textes de la fiche et les notes de revue renvoient seulement à la
  politique de confidentialité.

## Audit face à la revue

Vérifié le 2026-12-08 face aux
[App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) (mises à
jour le 16 octobre 2026). Refaites la recherche dans `apple/App`, `apple/Extensions` et
`apple/Packages/HubKit/Sources` avant chaque soumission.

| Règle | Ce qu'Apple vérifie | Où en est Lineup |
|---|---|---|
| 2.1(a) App complète | Un accès complet pour la revue : un compte de démo, ou un mode démo complet, et des services en ligne | Pas de compte ni de serveur chez nous. « Essayer la démo » sur le premier écran fait tourner toute l'app sur des données fictives, sans réseau (`HubStore/DemoMode.swift`), signalée par un bandeau sur chaque liste. Les notes de revue disent où la trouver et proposent un hub de test réel |
| 2.3.3, 2.3.8, 2.3.14 Captures et visuels | L'app en usage, pour tous publics, sans promesse trompeuse | Prises sur les données de démo par `apple/AppStore/screenshots.sh` : de vrais écrans, des personnes et des dépôts fictifs |
| 2.3.7 Nom, sous-titre, mots-clés | 30 caractères, nom unique, ni marque tierce ni nom d'une autre app | « Lineup » et « Lineup Assistant » sont pris : voir [le nom](#nom-et-sous-titre). `forbidden_words.txt` tient les marques tierces hors des textes |
| 2.5.1 API publiques | Aucune API privée | Aucune en Release : le seul `dlsym` (captures Mac) ne compile qu'en Debug ; ni `NSSelectorFromString`, ni `NSClassFromString`, ni framework privé |
| 2.5.4 Modes d'arrière-plan | Chaque mode déclaré sert à son usage | `location` était déclaré sans servir (les changements significatifs et la surveillance de régions n'ont besoin d'aucun mode) : retiré. `audio` joue les annonces vocales d'une séance guidée écran verrouillé ; `fetch` et `remote-notification` rafraîchissent les listes et les widgets |
| 2.5.6 Navigation web | WebKit pour tout navigateur intégré | Aucune vue web : les liens s'ouvrent dans Safari. Le navigateur à distance du serveur n'est jamais montré dans l'app |
| 4.2 Fonctionnalité minimale | Plus qu'un site web, utile seule | App native iPhone et Mac (widgets, activités en direct, commandes, Raccourcis, barre des menus, copie hors ligne). Elle a besoin du serveur de l'utilisateur, et la démo montre tout sans lui |
| 4.5.4 Notifications | Pas nécessaires au fonctionnement | L'app marche entièrement sans elles ; elles sont demandées à la dernière étape de l'accueil, facultatives |
| 5.1.1(i) Politique de confidentialité | Un lien dans App Store Connect **et dans l'app** | Il manquait dans l'app : Réglages › À propos renvoie maintenant à la politique de confidentialité et à la page d'assistance (`LINEUP_SITE_HOST`) |
| 5.1.1(ii), (iii) Autorisations | Des textes d'usage, seulement ce que la fonction demande | Chaque texte d'usage est présent et dit où vont les données (appareil photo, photos, micro, Face ID, position pendant l'utilisation et toujours, AlarmKit, réseau local) |
| 5.1.1(v) Suppression de compte | Suppression dans l'app quand elle crée des comptes | Aucun compte n'est créé. Désappairer efface le jeton et les données de l'appareil |
| 5.1.2(i) IA tierce | Dire où vont les données personnelles, y compris vers une IA tierce, et obtenir l'accord | L'app n'envoie rien à un fournisseur d'IA : c'est le hub de l'utilisateur qui appelle le fournisseur choisi par l'utilisateur, avec son propre compte. Réglages › À propos le dit, comme la politique de confidentialité et les notes de revue. Risque restant : la revue peut quand même demander un accord dans l'app ; la réponse est que l'utilisateur a configuré ce fournisseur sur son propre serveur |
| 1.2 Contenu des utilisateurs | Filtrage et signalement pour un contenu partagé entre utilisateurs | Rien n'est partagé entre utilisateurs : chacun ne voit que les données de son propre hub |
| 5.2.1 Marques tierces | Aucune marque sans autorisation | Aucune dans les textes de la fiche (`forbidden_words.txt`). Dans l'app, GitHub et Azure DevOps nomment les sources des listes Pro, et « Claude » l'agent de code que font tourner les ordinateurs de l'utilisateur (cinq textes, comme « Confier à Claude… ») : ils disent ce que l'utilisateur a connecté, pas qui a fait l'app. La revue peut quand même poser la question ; il faudra alors les formuler de façon générique |
| Conformité export | Le chiffrement déclaré | `ITSAppUsesNonExemptEncryption` vaut `NO` : seulement la pile HTTPS d'Apple, le trousseau et un hash SHA-256, tous exemptés. Aucune question par build |
| Données personnelles dans le build | Rien de personnel dans un build public | Rien dans le code, les données d'exemple ni les textes (des noms comme Jo et Sam, des hôtes `example.com`). Le nom de l'assistant vient du hub (`GET /about`, « Assistant » par défaut) ; seul `LINEUP_ASSISTANT_NAME` pourrait en ajouter un, voir plus haut |
| Outils de débogage | Pas de menu de test dans le build de l'App Store | La galerie de composants ne s'ouvre qu'en Debug ; les crochets de captures (`-HubMock`, `-HubRoute`…) ne répondent qu'à des arguments de lancement |

Trouvé et laissé tel quel, sans bloquer la revue :

- Les entrées `NSExceptionDomains` des deux `Info.plist` sont des plages d'IP
  (`10.0.0.0/8`…), qu'App Transport Security ne lit pas ; ATS ne s'applique de toute façon pas
  aux adresses IP, donc le HTTP simple vers une adresse de la maison marche quand même, et
  c'est `HubClient` qui le limite aux plages du réseau de la maison. Un hub nommé
  `quelquechose.local` demanderait `NSAllowsLocalNetworking`.
- L'app iPhone est pour iPhone seulement (`TARGETED_DEVICE_FAMILY` 1), donc aucune capture
  iPad n'est demandée ; la revue peut quand même l'ouvrir sur un iPad, où elle tourne en mode
  iPhone.

## Textes de la fiche

Le français est la langue principale de l'app (`developmentLanguage: fr`). Collez chaque bloc
dans App Store Connect › l'app › la version (description, mots-clés, texte promotionnel,
nouveautés, URL) et › Informations sur l'app (nom, sous-titre). L'espagnol et le chinois
sont des brouillons pour plus tard : n'ajoutez ces langues qu'une fois que l'interface de
l'app les parle.

### Nom et sous-titre

Le simple « Lineup » est pris sur l'App Store, et « Lineup Assistant » aussi (vérifié le
2026-12-08). Le nom sur l'écran d'accueil reste « Lineup » (`CFBundleDisplayName`). Un nom
est unique sur tout le store : s'il est refusé, prenez la ligne suivante de
`metadata/<locale>/name_options.txt`, avec son sous-titre.

| Langue | Premier choix | Ensuite |
|---|---|---|
| Français | Lineup – Assistant personnel | Lineup – Ton propre assistant · Lineup – Agent auto-hébergé · Lineup - Home Agent |
| Anglais | Lineup: Your Own Assistant | Lineup – Personal Assistant · Lineup – Self-Hosted Agent · Lineup - Home Agent |
| Espagnol | Lineup – Asistente personal | |
| Chinois | Lineup – 私人助理 | |

<!-- metadata: fr-FR/name.txt -->
```text
Lineup – Assistant personnel
```

<!-- metadata: fr-FR/subtitle.txt -->
```text
Ta journée, depuis ton serveur
```

<!-- metadata: en-US/name.txt -->
```text
Lineup: Your Own Assistant
```

<!-- metadata: en-US/subtitle.txt -->
```text
Runs on a server you control
```

### Français

<!-- metadata: fr-FR/promotional_text.txt -->
```text
Tout ce qui t’attend au même endroit : revues, rappels, séances et repas, depuis l’assistant que tu héberges toi-même. Pas encore de serveur ? Essaie la démo.
```

<!-- metadata: fr-FR/description.txt -->
```text
Lineup est l’app de ton assistant personnel, qui tourne sur ton propre serveur : ton hub. L’assistant garde un œil sur ton travail et ta journée ; Lineup te montre ce qui t’attend, sur iPhone et sur Mac, et te laisse agir en un geste.

TON SERVEUR, TES RÈGLES
Lineup ne parle qu’au hub avec lequel tu l’appaires. Pas de compte chez nous, pas de mesure d’audience, pas de publicité, aucun suivi. Les règles de sécurité de l’assistant, ce qu’il peut faire seul et ce qui attend toujours ton accord, sont appliquées par le code du serveur, pas laissées à un prompt. Lineup te montre ses demandes et te laisse les accorder ou les retirer.

CE QU’ELLE MONTRE
• Aujourd’hui : ce qui t’attend, pro et perso, en une phrase et une liste.
• Pro : les pull requests et les vérifications de CI qui attendent une revue ou une correction, tes rappels, les tâches confiées à un de tes ordinateurs et les sessions de tes agents de code.
• Perso : des programmes d’entraînement avec un déroulé guidé, des annonces vocales et une activité en direct ; des recettes pas à pas ; un journal des repas à partir d’une photo ou d’une phrase ; des minuteurs de cuisine qui sonnent même en silencieux.
• Savoir : les notes que ton assistant garde, avec la recherche et les liens entre elles.
• Lieux : les lieux que ton assistant surveille, et ce qu’il fait quand tu arrives ou repars. Facultatif, désactivé par défaut.
• La discussion avec ton assistant, à l’écrit ou à la voix.
Ton hub décide de ce que Lineup montre : une fonctionnalité coupée là-bas quitte l’app sur tous tes appareils, et revient avec ses données quand tu la rallumes.

FAITE POUR TON IPHONE ET TON MAC
Widgets, commandes du centre de contrôle, activités en direct, Raccourcis, Spotlight, et sur le Mac un menu dans la barre des menus, des raccourcis clavier et une palette de commandes. Tout reste lisible hors ligne, et ce que tu changes hors ligne part dès que la connexion revient. Face ID ou Touch ID peut verrouiller l’espace Pro.

POUR COMMENCER
Lineup a besoin d’un hub : le serveur open source avec lequel elle s’appaire, que tu installes toi-même en quelques étapes. Tape l’adresse de ton hub, puis appaire l’app avec le code qu’il te donne, un QR code ou un lien.
Pas encore de serveur ? Touche « Essayer la démo » sur le premier écran pour découvrir toute l’app sur des données d’exemple. Rien n’est envoyé nulle part, et tu quittes la démo depuis Réglages.

LANGUES
Français et anglais.
```

<!-- metadata: fr-FR/keywords.txt -->
```text
auto-hébergé,agent,ia,rappels,pull request,revue de code,séance,recettes,repas,widgets,vie privée
```

<!-- metadata: fr-FR/release_notes.txt -->
```text
Première version sur l’App Store. Pas encore de serveur ? Touche « Essayer la démo » sur le premier écran.
```

URL d'assistance `https://lineup-agent.tech/fr/docs/support/`, URL de la politique de
confidentialité `https://lineup-agent.tech/fr/docs/privacy/`.

### Anglais

<!-- metadata: en-US/promotional_text.txt -->
```text
Everything that waits for you, in one place: reviews, reminders, workouts and meals, from the assistant you host yourself. No server yet? Try the demo.
```

<!-- metadata: en-US/description.txt -->
```text
Lineup is the app of your personal assistant, which runs on your own server: your hub. The assistant keeps an eye on your work and your day; Lineup shows you what needs you, on iPhone and Mac, and lets you act on it in a tap.

YOUR SERVER, YOUR RULES
Lineup talks only to the hub you pair it with. No account with us, no analytics, no ads, no tracking. The assistant's safety rules, what it may do on its own and what always waits for your approval, are enforced in the server's code rather than left to a prompt. Lineup shows its requests and lets you grant or revoke them.

WHAT IT SHOWS
• Today: what waits for you across work and personal life, in one sentence and one list.
• Work: the pull requests and CI checks that need a review or a fix, your reminders, the tasks you handed off to one of your computers, and the sessions your coding agents ran.
• Personal: workout programmes with a guided runner, voice cues and a Live Activity; recipes step by step; a meal journal from a photo or a sentence; kitchen timers that ring even in silent mode.
• Knowledge: the notes your assistant keeps, searchable and linked to each other.
• Places: the places your assistant watches, and what it does when you arrive or leave. Optional and off by default.
• A chat with your assistant, typed or spoken.
Your hub decides what Lineup shows: a feature you turn off there leaves the app on every device, and comes back with its data when you turn it on again.

MADE FOR YOUR IPHONE AND YOUR MAC
Widgets, Control Center controls, Live Activities, Shortcuts, Spotlight, and on the Mac a menu bar extra, keyboard shortcuts and a command palette. Everything stays readable offline, and what you change offline is sent when you are back online. Face ID or Touch ID can lock the work space.

GETTING STARTED
Lineup needs a hub: the open-source server it pairs with, which you install yourself in a few steps. Type your hub's address, then pair with the code it gives you, a QR code or a link.
No server yet? Tap "Try the demo" on the first screen to explore the whole app on sample data. Nothing is sent anywhere, and you leave the demo from Settings.

LANGUAGES
English and French.
```

<!-- metadata: en-US/keywords.txt -->
```text
self-hosted,agent,ai,reminders,pull request,code review,workout,recipes,meal log,widgets,privacy
```

<!-- metadata: en-US/release_notes.txt -->
```text
First release on the App Store. No server yet? Tap "Try the demo" on the first screen.
```

URL d'assistance `https://lineup-agent.tech/docs/support/`, URL de la politique de
confidentialité `https://lineup-agent.tech/docs/privacy/`.

### Brouillons espagnol et chinois

Les mêmes champs sont dans [metadata/es-ES](../../apple/AppStore/metadata/es-ES) et
[metadata/zh-Hans](../../apple/AppStore/metadata/zh-Hans), dans les limites d'Apple. Le site
n'a pas de pages en espagnol ni en chinois : leurs URL sont les anglaises. Vérifiez le libellé
du bouton de démo (« Probar la demo », « 试用演示 ») face à la traduction de l'app avant de
les utiliser.

### Notes pour la revue

App Store Connect › la version › Informations pour la revue › Notes. Connexion requise :
**non**. Contact : une personne qui répond dans la journée. Les notes restent en anglais,
la langue de la revue.

<!-- metadata: review_information/notes.txt -->
```text
Lineup is the app of a personal assistant the user hosts on their own server, called their "hub" (open-source software: github.com/robinalexandre/lineup). There is no account and no backend of ours: the app talks only to the hub the user pairs it with. A reviewer has no hub, so the app has a built-in demo on fictional sample data that shows every screen and feature. In the demo nothing is sent over the network.

HOW TO REVIEW (iPhone)
1. Launch the app. The first screen is "Welcome" ("Bienvenue" in French).
2. Tap "Try the demo" ("Essayer la démo"), the text button under "Pair this device".
3. The app opens on sample data. A banner at the top of the lists says it is a demo and that nothing is sent.
4. Every tab can be explored: Today, Work (Pro), Personal (Perso), the assistant's chat, Places, Search. Settings is the gear button at the top of Today.
5. Settings > About has the privacy policy and support links, and "Leave the demo", which returns to the first screen. The banner has the same button.
The interface follows the device language: English or French.

ON THE MAC
The same "Try the demo" button is in the welcome window. Leave the demo from the banner, or Lineup > Settings (Cmd-,) > About.

A LIVE SERVER, IF YOU PREFER
If you would rather pair with a real hub, reply in App Store Connect and we will send the address of a test hub and a pairing code valid during your review.

THE ASSISTANT AND AI
The assistant's answers are written by the AI model the user chose on their own server, with their own provider account or a model running on their own machine. The app only shows them. The publisher runs no AI service and receives no content; Settings > About and the privacy policy say so. In the demo the assistant's answers are canned sample text.

PERMISSIONS
All optional, asked when the feature is first used:
- Notifications and alarms: the onboarding's last step (not shown in the demo). Alarms ring kitchen and workout timers.
- Camera: photographing a meal, scanning the pairing QR code.
- Photo library: attaching a photo to a meal.
- Microphone: a voice message to the assistant.
- Face ID: optional lock of the work space and of the position history.
- Location: off by default, turned on by the user in Settings > Devices > Location. It uses region monitoring and significant location changes for the user's own places, never continuous tracking, and sends them only to the user's own hub.
- Local network: reaching a hub that runs at home.

BACKGROUND MODES
- audio: the spoken cues of a guided workout keep playing while the screen is locked (Personal > a workout programme > start the guided session, then lock the phone).
- fetch and remote-notification: refresh the lists and widgets when the hub reports a change.
Notifications are optional: the app works fully without them.

ENCRYPTION
Only Apple's HTTPS stack, Keychain and a SHA-256 hash (exempt). ITSAppUsesNonExemptEncryption is NO.
```

## Questionnaires

### Catégorie et copyright

- Catégorie principale **Productivité**, secondaire **Utilitaires**.
- Copyright : `2026 The Lineup contributors` (mettez le nom de l'éditeur si vous préférez ;
  il s'affiche sur la fiche).
- Droits sur le contenu : l'app ne montre que les propres données de l'utilisateur, aucun
  contenu tiers.
- Prix : gratuit, sans achat intégré.

### Classification par âge

App Store Connect › Informations sur l'app › Classification par âge. Résultat attendu :
**9+**, à cause du contenu santé et bien-être.

| Question | Réponse | Pourquoi |
|---|---|---|
| Contrôle parental | Non | |
| Vérification de l'âge | Non | |
| Accès web illimité | Non | Pas de navigateur intégré ; les liens s'ouvrent dans Safari |
| Contenu généré par les utilisateurs | Non | Rien n'est partagé entre utilisateurs |
| Réseaux sociaux | Non | |
| Messagerie et discussion | Non | La discussion se fait avec l'assistant de l'utilisateur, jamais avec d'autres personnes |
| Position partagée | Non | La position ne va qu'au serveur de l'utilisateur, jamais à une autre personne |
| Publicité | Non | |
| Thèmes pour adultes (grossièretés, horreur, alcool, rencontres) | Aucun | |
| Informations médicales ou de traitement | Aucune | |
| Santé ou bien-être | **Oui** | Estimations de calories et de protéines, conseils sur les repas, programmes d'entraînement |
| Sexualité, nudité, violence, armes | Aucune | |
| Jeux d'argent, simulés, concours, coffres à butin | Aucun | |

### App Privacy

App Store Connect › App Privacy. URL de la politique de confidentialité :
`https://lineup-agent.tech/docs/privacy/`.

- **Collectez-vous, vous ou vos partenaires, des données depuis cette app ?** **Non**
  (« Données non collectées »).
- Pourquoi : Apple compte comme collecté ce qui quitte l'appareil de façon à ce que l'éditeur
  ou ses partenaires puissent le lire au-delà du traitement de la requête. Tout ce que
  Lineup envoie va au serveur de l'utilisateur, que l'éditeur ne peut pas joindre ; l'app n'a
  ni mesure d'audience, ni publicité, ni SDK de plantage, ni SDK tiers (son seul paquet,
  swift-markdown d'Apple, tourne sur l'appareil) ; aucun relais de notifications ne tourne
  ([avant de soumettre](#avant-de-soumettre)). Les rapports de plantage viennent du partage
  facultatif d'Apple, qui ne se déclare pas.
- **Suivi** : non. `NSPrivacyTracking` vaut false et il n'y a aucun domaine de suivi.

## Captures d'écran

Prises sur les données de démo avec `sh apple/AppStore/screenshots.sh` (clair, 9:41,
batterie pleine), et gardées sur la branche
[chore/proof/app-store-screenshots](https://github.com/robinalexandre/lineup/tree/chore/proof/app-store-screenshots).

| Plateforme | Taille | Demandé | Fichiers |
|---|---|---|---|
| iPhone 6,9" | 1320 × 2868 portrait | Oui, de 1 à 10 ; les iPhone plus petits les reprennent | `iphone-6.9/<langue>/01-today.png` … `07-places.png` (7) |
| iPad | | Non : l'app est pour iPhone seulement | |
| Mac | 2560 × 1600 | Oui, pour la plateforme Mac | `mac/<langue>/01-today.png` … `05-knowledge.png` (5) |

L'ordre sur la fiche : Aujourd'hui, une pull request, Pro, Perso, les repas, le savoir, les
lieux ; sur le Mac : Aujourd'hui, une pull request, le sport, les repas, le savoir. Le
français est là aujourd'hui ; les images anglaises viennent du même script une fois que
l'app parle anglais (`LINEUP_SHOT_LANGUAGE=en`).

## Dans App Store Connect, pas à pas

1. **Créez la fiche de l'app** (Apps › + › Nouvelle app), si elle n'existe pas :
   plateformes iOS (ajoutez macOS plus tard), le nom pris dans [le nom](#nom-et-sous-titre),
   langue principale français, le bundle id du build de l'App Store (`LINEUP_BUNDLE_ID`), un
   SKU de votre choix (`lineup-ios`).
2. **Obtenez un build** : lancez le workflow App Store dans Xcode Cloud (distribution
   « TestFlight and App Store »). Le build apparaît dans TestFlight après traitement ;
   installez-le une fois depuis TestFlight, touchez « Essayer la démo », et vérifiez que
   Réglages › À propos ouvre les deux pages.
3. **Informations sur l'app** : nom et sous-titre par langue (ajoutez l'anglais avec le
   « + » à côté de la langue), catégorie, droits sur le contenu, classification par âge
   (plus haut).
4. **Prix et disponibilité** : gratuit ; tous les pays, ou la France et l'UE d'abord.
5. **App Privacy** : l'URL de la politique de confidentialité, puis « Données non
   collectées » (plus haut).
6. **La version (1.0)** : pour le français et l'anglais, le texte promotionnel, la
   description, les mots-clés, l'URL d'assistance, les nouveautés ; les captures de l'iPhone
   6,9" ; puis **Build** › choisissez le build Xcode Cloud ; Informations pour la revue : pas
   de connexion, le contact, les notes.
7. **Publication** : « Publier manuellement cette version », la première fois.
8. **Ajouter pour la revue**, puis **Soumettre**. La première revue prend en général d'un
   jour à quelques jours ; une question arrive dans les messages d'App Store Connect
   (Resolution Center).
9. **Le Mac, quand il est prêt** : sur la même fiche, « + » à côté des plateformes › macOS.
   Il partage le bundle id (un seul achat pour les deux) ; il lui faut son propre build
   (l'archive `Lineup-macOS` du workflow), ses captures Mac, et sa propre soumission.
10. **Les mises à jour** : augmentez `MARKETING_VERSION` dans `apple/Config/Base.xcconfig`,
    lancez le workflow, créez la nouvelle version dans App Store Connect, écrivez
    `release_notes.txt`, soumettez.

## Ce qui fait d'habitude refuser une telle app

| Motif | Comment il a été devancé |
|---|---|
| 2.1 : la revue ne passe pas le premier écran sans serveur ni compte | « Essayer la démo » sur le premier écran, toute l'app sur des données d'exemple ; les notes disent où elle est et proposent un hub de test réel |
| 2.1 : la revue ne trouve pas une fonction que les notes ou la description nomment | Les notes passent chaque onglet en revue et disent où sont les Réglages, la sortie de la démo et la politique |
| 2.5.4 : un mode d'arrière-plan qu'on ne voit pas servir | `location` retiré ; les notes disent comment entendre `audio` fonctionner |
| 5.1.1(i) : pas de politique de confidentialité dans l'app | Réglages › À propos y renvoie |
| 5.1.2(i) : des données envoyées à une IA tierce sans le dire | L'app n'envoie rien à une IA ; À propos, la politique et les notes disent que le serveur de l'utilisateur appelle le fournisseur qu'il a choisi |
| 4.2 : « l'app dépend d'un service externe et fait peu de choses seule » | La description dit que c'est l'app d'un serveur auto-hébergé, et la démo montre une app native complète |
| 2.3 : une fiche qui ne correspond pas à l'app, ou un texte provisoire | Des textes écrits à partir des écrans de la démo ; `check_metadata.py --release` refuse un texte provisoire ou un mot interdit |
| 5.1.1 : une autorisation demandée au lancement sans raison | Chaque autorisation est demandée au premier usage de sa fonction, avec un texte d'usage qui dit où vont les données |
