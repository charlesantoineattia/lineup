---
source: docs/apple.md
source-sha256: 589abb272a08493575a9a447d3fff037a4598b3bb6785d4b2ce4c89167af388e
---

# Si vous utilisez des appareils Apple : Rappels, Notes et Localiser

| | |
|---|---|
| **Ce que ça fait** | Les Rappels Apple lus, ajoutés, modifiés et cochés ; les Notes Apple cherchées et lues ; vos appareils retrouvés avec Localiser. |
| **Ce qu'il vous faut** | Un compte iCloud avec la protection avancée des données désactivée, l'extra `icloud`, et une connexion (le mot de passe de l'identifiant Apple et un code de double authentification) tapée dans le conteneur de l'agent, ou depuis la discussion quand `PUBLIC_URL` est réglé, et refaite quand Apple y met fin. |
| **Réglages** | `ICLOUD_APPLE_ID` ; en option `ICLOUD_REMINDER_LISTS`, `ICLOUD_REMINDERS_DEFAULT_LIST`, `ICLOUD_NOTES`, `ICLOUD_FIND_MY`, `ICLOUD_FIND_MY_KEEP_ALIVE_MINUTES`, et `PUBLIC_URL` pour la connexion depuis la discussion ; l'élément `apple` de l'assistant d'installation. |
| **Vérifier que ça marche** | La commande de connexion affiche `Logged in: N Reminders lists` ; demandez ensuite « quels sont mes rappels ? ». |
| **Vérifié** | Pas essayé avec le vrai service depuis ce dépôt : seulement la suite de tests, avec un iCloud simulé. La connexion depuis la discussion et le maintien en vie de Localiser servent dans un déploiement privé de ce code ([plus bas](#quand-la-connexion-expire)). |

En option, et utile seulement avec un compte iCloud. Sans lui, l'assistant crée quand même
des rappels sur un iPhone : le Raccourci Siri les crée à partir des `actions` de l'agent
([siri-shortcut.md](siri-shortcut.md)) et envoie ceux qui restent ouverts avec le point du
matin. Cette page sert quand vous voulez davantage : que l'assistant lise et modifie vos
rappels de lui-même, depuis n'importe quel client (un push, une discussion, un point du
matin programmé), qu'il lise vos notes et qu'il retrouve vos appareils.

Le reste de l'univers Apple se trouve ailleurs : l'agenda, les anniversaires des contacts
et iCloud Mail passent par les protocoles standards avec un mot de passe pour app
([mail-calendar.md](mail-calendar.md)), iCloud Drive par rclone
([drives.md](drives.md)), une Apple TV ou des HomePod sur le réseau de la maison
([home-devices.md](home-devices.md)).

## Ce que l'assistant peut faire

- **Rappels** : il lit les rappels ouverts de toutes les listes (ou de
  `ICLOUD_REMINDER_LISTS`), en ajoute un (`create_reminder`), change son titre, sa date
  d'échéance ou ses notes (`update_reminder`), et le coche (`complete_reminder`). Un rappel
  récurrent passe à sa date suivante, comme sur l'iPhone, quand sa règle est « tous les
  N jours, semaines, mois ou ans » ; avec toute autre règle (des jours de la semaine
  précis, le dernier jour du mois, une date de fin), l'assistant ne sait pas calculer la
  date suivante et vous demande de le cocher sur un appareil, pour qu'une série ne
  s'arrête jamais par erreur. Sans liste précisée, un nouveau rappel va dans
  `ICLOUD_REMINDERS_DEFAULT_LIST`, sinon dans la liste qui a le plus de rappels ouverts.
- **Notes** : il cherche dans les notes par des mots de leur titre ou de leur texte, et en
  lit une en entier. Les notes verrouillées restent fermées. Il n'écrit pas de notes (voir
  plus bas).
- **Localiser** : vos appareils et, à la demande, ceux des membres de votre famille
  (chacun avec le prénom de son propriétaire), localisés quand vous le demandez : en ligne
  ou non, batterie et charge, position, à la maison ou non (`HOME_LATITUDE`,
  `HOME_LONGITUDE`), un lien vers la carte ; et le son qui aide à en retrouver un. Le mode
  Perdu et l'effacement ne sont pas proposés.

Ce qu'il peut faire de lui-même :

- Les écritures (un rappel ajouté, modifié ou coché, un appareil qu'on fait sonner) se
  font tout de suite quand votre propre message le demande. Une fois que quelque chose a
  été lu dans la demande, rappels compris, elles attendent votre accord, affichées en
  entier dans la liste sous la réponse.
- Lire des rappels ou des notes fait de la demande, comme la lecture d'un mail, une demande
  qui a lu un contenu extérieur (un mail, une page web…), dite *non sûre* : des
  rappels peuvent venir de listes partagées, des notes de dossiers partagés.
- L'endroit où sont les gens est privé : après une lecture de Localiser, la demande
  n'ouvre aucun nouveau site choisi par l'assistant et une recherche sur le web attend
  votre accord, pour qu'aucune adresse ni recherche ne puisse faire sortir une position.
  Faire sonner un appareil se fait quand même tout de suite.

## Comment ça marche, et ce que ça vous coûte

Apple ne propose aucune API publique pour ces apps. L'agent utilise
[pyicloud](https://github.com/timlaing/pyicloud), qui parle l'API privée d'icloud.com. Elle
est figée sur une version (`pyicloud==2026.10.1` dans `pyproject.toml`), car Apple change
cette API sans prévenir et la bibliothèque suit : attendez-vous à ce que cette fonction
casse de temps en temps, jusqu'à ce que la version soit relevée.

- La connexion demande **le vrai mot de passe de l'identifiant Apple et un code de double
  authentification**. Ces services refusent les mots de passe pour app. Vous tapez les deux
  dans le conteneur de l'agent, ou depuis la discussion
  ([plus bas](#se-reconnecter-depuis-la-discussion)) ; l'agent ne garde que la session de
  confiance que laisse cette connexion (`DATA_DIR/icloud-web`, sur le volume de l'agent,
  lisible par l'agent seul), jamais le mot de passe. Cette session est une clé pour tout le
  compte iCloud : traitez la machine qui fait tourner l'agent en conséquence.
- La **protection avancée des données** doit être désactivée, et « Accéder aux données
  iCloud sur le web » activé (Réglages > votre nom > iCloud sur l'iPhone).
- Les rappels sont lus en entier une fois depuis leur flux de changements, puis seulement
  ce qui a changé : un appel reste à quelques requêtes, même avec des centaines de rappels.
- Un appel à Localiser demande à chaque appareil, ceux de la famille compris, une position
  fraîche et attend les réponses quelques secondes : cela coûte un peu de batterie aux
  appareils.
- Les notes ne peuvent pas être écrites : la bibliothèque ne fait que les lire, et le
  contenu d'une note est un document à versions que l'agent devrait construire lui-même ;
  une erreur pourrait abîmer la note sur tous les appareils.

## Installation

`python3 scripts/setup.py` vous le demande quand vous choisissez `apple` dans son menu. À
la main :

1. Installez la bibliothèque. Avec Docker, ajoutez `icloud` à `EXTRAS` dans `.env` (par
   exemple `EXTRAS=documents,icloud`) et reconstruisez ; sans Docker,
   `pip install ".[icloud]"`.
2. Dans `.env` : `ICLOUD_APPLE_ID=you@example.com`, puis `scripts/dc up -d --build`.
   `ICLOUD_NOTES=false` ou `ICLOUD_FIND_MY=false` laisse l'un des deux de côté.
3. Connectez-vous, dans l'agent en marche (le mot de passe est demandé, sans s'afficher) :
   ```bash
   scripts/dc exec agent python -m lineup_agent.icloud_web
   ```
   Acceptez la connexion sur l'un de vos appareils et tapez le code à six chiffres. C'est
   terminé seulement quand il affiche `Logged in: N Reminders lists`. Sans Docker, lancez
   la même commande `python -m` sous l'utilisateur qui fait tourner l'agent, depuis le
   dossier où il tourne, pour que la session arrive dans son `DATA_DIR`.
4. Demandez « quels sont mes rappels ? », « où est mon téléphone ? ».

Tant que l'étape 3 n'est pas faite, les outils existent et répondent qu'il faut se
connecter.

## Quand la connexion expire

Combien de temps dure une session, c'est Apple qui le décide ; comptez en semaines, pas en
mois, et attendez-vous à ce qu'elle se termine plus tôt quand vous changez le mot de passe
de l'identifiant Apple ou que vous déconnectez des appareils.

- Quand Apple y met fin, chaque outil répond « The iCloud login (Reminders, Notes, Find My)
  has expired », et l'assistant vous explique comment vous reconnecter : depuis la
  discussion quand `PUBLIC_URL` est réglé (ci-dessous), ou en refaisant l'étape 3. Faites
  l'étape 3 dans le conteneur de l'agent : lancée sur la machine hôte, elle laisserait la
  session là où l'agent ne regarde jamais.
- **Localiser garde un identifiant à lui** dans la session, qu'Apple abandonne bien avant
  la session elle-même, parfois quelques heures après la connexion, alors que Rappels et
  Notes continuent de marcher ; seul le mot de passe le renouvelle, et l'agent ne le garde
  pas. L'agent le maintient donc en service : toutes les
  `ICLOUD_FIND_MY_KEEP_ALIVE_MINUTES` (5), il demande à Localiser la liste des appareils
  telle que Localiser la connaissait en dernier, ce qui ne localise rien et ne coûte pas
  de batterie aux appareils. Si Apple l'abandonne quand même, Localiser répond « Find My
  asks for the Apple ID password again », le maintien en vie cesse de demander jusqu'à la
  prochaine connexion, et le journal indique combien de temps après sa dernière réponse il
  a expiré. La même connexion le fait revenir. Si vous voulez surtout les rappels, mettez
  `ICLOUD_FIND_MY=false` et ne vous en souciez pas.

### Se reconnecter depuis la discussion

Avec `PUBLIC_URL` réglé (l'adresse de l'agent que votre téléphone peut joindre, comme pour
l'app Lineup ou une recherche d'image inversée), vous pouvez refaire la connexion depuis la
discussion, sans ordinateur : dites « reconnecte iCloud » quand l'assistant vous annonce
que la connexion a expiré.

1. L'assistant envoie un lien vers une page à lui (`PUBLIC_URL/v1/icloud/login`), valable
   dix minutes et une seule fois. Ouvrez-la et tapez-y le mot de passe de l'identifiant
   Apple. Il va de votre navigateur à l'agent, puis à Apple ; il ne passe jamais par la
   discussion ni par le modèle, n'est ni journalisé ni gardé, et l'agent l'efface de la
   mémoire de pyicloud dès qu'Apple a répondu.
2. Apple affiche un code à six chiffres sur vos appareils. Donnez-le à l'assistant dans la
   discussion ; au bout de trois codes faux, ou de dix minutes, la connexion recommence.
   Le code est masqué dans le journal de l'agent.
3. Rappels, Notes et Localiser remarchent aussitôt, avec la nouvelle session : pas besoin
   de redémarrer.

La page ne charge rien, n'exécute aucun script, ne peut pas être intégrée dans une autre
page et n'envoie qu'à elle-même ; l'état du lien n'apparaît jamais dans le journal des
accès. L'assistant ne demande jamais le mot de passe dans la discussion, et une tâche
programmée ne peut pas lancer la connexion. Sans `PUBLIC_URL`, il n'y a ni page ni outil
`icloud_login` : l'étape 3 est le seul moyen.

Rien de tout cela n'a encore été essayé avec un vrai compte iCloud : la suite de tests le
fait tourner avec un compte simulé, et votre compte peut être différent (un identifiant
Apple géré, une région où iCloud sur le web est servi autrement). Si la connexion
elle-même échoue, regardez d'abord les tickets du projet pyicloud.
