---
source: docs/install.md
source-sha256: fec6f478e7fb65b6e9ff3a4d324f209e6378676d1e8537f6dd85247cfeabf11e
---

# Installer sur un serveur, en une commande

Pour un nouveau serveur loué chez un hébergeur, ou tout ordinateur sous Debian ou Ubuntu :
une commande, ou un bloc collé à la création du serveur, installe Docker et Lineup, ouvre
une page d'installation dans votre navigateur pour les questions, et démarre Lineup à
chaque démarrage. Les questions sont celles de [setup.md](setup.md) ; tout ce que cela
fait peut se faire à la main à partir de là.

## Ce qu'il vous faut

- Un serveur sous **Ubuntu 24.04 ou 22.04, ou Debian 12**, et son accès root (ou un
  utilisateur avec `sudo`). N'importe quel hébergeur convient : Hetzner, DigitalOcean,
  Hostinger, OVHcloud, Scaleway, Linode, ou un ordinateur à la maison.
- **La mémoire et le disque selon ce que vous voulez lui faire faire** :
  [quelle taille de serveur](#quelle-taille-de-serveur), ci-dessous. Avec moins de 3,5 Go
  de mémoire et sans swap, l'installation ajoute un fichier de swap de 2 Go, dont la
  première construction a besoin.
- **Les ports 80 et 443** ouverts vers le serveur (dans le pare-feu de l'hébergeur, si
  vous en utilisez un), pour son certificat HTTPS et la page ; et le 22 pour SSH.
- Une clé d'API pour le modèle que vous choisissez (étape 2 de
  [setup.md](setup.md#2-le-modèle)), ou le jeton de votre abonnement Claude, ou un modèle
  local.

## Quelle taille de serveur

Choisissez la taille selon ce que vous voulez que Lineup fasse ; vous pourrez passer à une
offre plus grande ensuite, les données restent. Mesuré sur un serveur avec tout activé, au
repos : l'agent environ 1,2 Go de mémoire, la base de connaissances environ 0,85 Go, le
navigateur distant environ 1 Go, le pont WhatsApp 0,3 à 0,5 Go, l'agent de code environ
2,2 Go ; quelque 6 Go utilisés en tout.

| Ce que vous voulez | Mémoire | Processeurs | Disque | Chez Hostinger |
|---|---|---|---|---|
| **L'essentiel** : discussion, mails, agenda, mémoire, rêves ; l'IA par clé d'API ou votre abonnement Claude | 4 Go | 1 à 2 vCPU | 20 Go | KVM 1 |
| **Complet** (conseillé) : l'essentiel, plus WhatsApp, la base de connaissances, le navigateur distant, plusieurs boîtes mail | 8 Go | 2 vCPU | 40 Go | KVM 2 |
| **Avec l'agent de code** : des tâches de code sur vos dépôts, en plus de tout le reste | 16 Go | 4 vCPU | 80 Go | KVM 4 |

- **Le disque** : l'image de l'agent prend environ 0,8 Go sur le disque (0,3 Go à
  télécharger), Claude Code pour l'abonnement Claude compris. Le navigateur distant et le
  pont WhatsApp font environ 1 Go chacun à télécharger, davantage une fois décompressés ;
  l'agent de code garde des copies de vos dépôts et un cache de 5 Go au plus
  (`CODER_CACHE_MAX_GB`). Laissez de la place pour ce que l'agent garde (mails, documents,
  mémoire) et pour les mises à jour du système.
- **Une IA locale (Ollama)** n'est pas conseillée sur un serveur loué : sans carte
  graphique, un modèle répond lentement, et il lui faut 16 Go de mémoire ou plus en plus du
  reste. Une clé d'API ou votre abonnement Claude répondent plus vite pour moins cher.
- Les offres de Hostinger ([sa page VPS](https://www.hostinger.com/fr/vps), vérifiée le
  2026-12-08) : KVM 1, c'est 1 vCPU, 4 Go, 50 Go de disque ; KVM 2, 2 vCPU, 8 Go, 100 Go ;
  KVM 4, 4 vCPU, 16 Go, 200 Go. N'importe quel hébergeur convient avec les mêmes chiffres.

## Avec un terminal

Connectez-vous au serveur (`ssh root@<son adresse>`, ou la console web de l'hébergeur) et
lancez :

```bash
curl -fsSL https://raw.githubusercontent.com/robinalexandre/lineup/main/deploy/install.sh | sudo sh
```

Il installe ce qui manque, puis ouvre la page d'installation et dit où, avec son code :

```
lineup: installing Docker, from Docker's own script (get.docker.com)
lineup: fetching the code (main) into /opt/lineup
lineup: installed. One step is left, the questions: a name, the AI model, where you live, how
lineup: you talk to it. They write /opt/lineup/.env, readable by root only.
lineup: the setup page is open for an hour:  https://203.0.113.5/setup
lineup: its setup code (typed on the page; also in  sudo lineup setup-code):  7KQ4M-XH2PT-9WRCA
lineup: the browser may say the connection failed for a minute or two, while the address
lineup: gets its certificate: reload then.
lineup: or answer them in this terminal instead:  sudo lineup setup --terminal
```

Vous préférez lire le script avant de le lancer ? Téléchargez-le, lisez-le, puis lancez-le :

```bash
curl -fsSLO https://raw.githubusercontent.com/robinalexandre/lineup/main/deploy/install.sh
less install.sh
sudo sh install.sh
```

## Sans terminal : une cloud config

La plupart des hébergeurs acceptent une *cloud config* (aussi appelée *user data* ou
*cloud-init*) à la création d'un serveur : Hetzner appelle le champ **Cloud config**,
DigitalOcean **User data**. Collez-y tout
[deploy/cloud-init.yaml](../../deploy/cloud-init.yaml) :

```yaml
#cloud-config
write_files:
  - path: /etc/lineup/install.env
    permissions: "0644"
    content: |
      LINEUP_REF=main
runcmd:
  - [sh, -c, "curl -fsSL https://raw.githubusercontent.com/robinalexandre/lineup/main/deploy/install.sh | sh"]
```

Le serveur installe tout seul tout ce qu'il faut en quelques minutes après son premier
démarrage (son journal : `/var/log/cloud-init-output.log`), puis ouvre sa page
d'installation. Son code est sur la console du serveur (le panneau de l'hébergeur a une
vue console), ou avec `sudo lineup setup-code`.

La cloud config ne contient aucun secret, et ne doit pas en contenir : tout ce qui tourne
sur le serveur peut la relire, et l'hébergeur la garde. Elle peut contenir
`LINEUP_SETUP_HASH`, l'empreinte SHA-256 d'un secret d'installation créé dans votre
navigateur : inutile à qui la lit. Le navigateur qui l'a créé ouvre alors
`https://<le serveur>/setup#<le secret>` et vous ne tapez rien ; ce qui suit `#` n'est
jamais envoyé à un serveur, et la page le retire de la barre d'adresse.

## En un clic chez Hostinger

Le bouton **Déployer chez Hostinger** du site du projet crée un VPS dans votre propre compte
Hostinger et lance [deploy/hostinger.yml](../../deploy/hostinger.yml) avec le Docker
Manager de Hostinger. Le bouton est le lien de Hostinger lui-même
([son format](https://www.hostinger.com/support/deploy-on-hostinger-button)) :
`https://www.hostinger.com/docker-hosting?compose_url=<le fichier Compose>&REFERRALCODE=<code>` ;
le site ne l'affiche qu'avec le code de parrainage du projet, et le dit juste dessous.

Le Docker Manager lance ce seul fichier Compose et rien d'autre : pas de script
d'installation, pas de systemd, pas de commande `lineup`. Chaque partie du parcours
ci-dessus y est un conteneur, avec les mêmes règles :

- **Le code d'installation** est dans le journal du conteneur `setup` (Docker Manager, le
  projet, ses journaux), que seul votre compte Hostinger voit. Ce parcours n'a pas de
  secret créé dans le navigateur : le lien ne porte pas de cloud config.
- **Fermée ?** Après une heure sans usage, redémarrez le conteneur `setup` depuis le Docker
  Manager : un nouveau code est dans son journal. Une fois vos réponses prises, un
  redémarrage n'ouvre plus rien.
- **La part de root** est le conteneur `warden` : root à l'intérieur, sans les capacités
  dangereuses, sans aucun chemin de la machine ni socket Docker. Comme sur un serveur, il lit
  ce que la page écrit comme hostile, prend vos réponses une fois, écrit les réglages de
  l'agent avec un jeton d'API qu'il crée, crée les codes d'association (pendant 30 minutes,
  dix au plus), puis ferme l'installation pour de bon. La page tourne sous un utilisateur à
  elle et ne voit jamais les réglages de l'agent.
- **HTTPS** par Caddy, pour l'adresse IP du serveur, comme ci-dessus.

Ce qui change par rapport à un serveur installé par `install.sh` :

- **Tous les modèles sauf Ollama.** Une clé d'API, tout serveur compatible OpenAI, ou votre
  **abonnement Claude** : l'image publiée contient Claude Code, et la page demande le jeton
  de `claude setup-token` exactement comme sur un serveur installé ci-dessus (la même
  vérification, gardé seulement dans le fichier de réglages de l'agent, jamais affiché ni
  journalisé). Ollama n'est pas proposé : rien d'autre ne tourne à côté de l'image, et un
  petit serveur sans carte graphique ne ferait de toute façon pas bien tourner un modèle
  ([quelle taille de serveur](#quelle-taille-de-serveur)).
- **Le fichier de réglages** est en `root:10001` mode 640 (l'agent tourne en 10001 et le
  lit, en lecture seule), là où un serveur installé ci-dessus l'a en mode 600 pour root
  seul.
- **La page s'arrête d'elle-même.** À la fin de l'installation, le `warden` cesse de lire ce
  que la page écrit et vide son dossier, mais il ne peut pas supprimer son conteneur (il
  faudrait le socket Docker, que rien n'obtient ici). Une page prise en main pourrait
  continuer de répondre à `/setup` ; elle ne détiendrait aucun secret et rien ne lirait ce
  qu'elle écrit. Arrêtez le conteneur `setup` dans le Docker Manager pour en être sûr.
- **Les mises à jour et les réglages** passent par le Docker Manager : une version d'image
  plus récente dans le fichier Compose, les journaux des conteneurs pour voir ce qui se
  passe. Les fonctions ajoutées plus tard demandent le fichier de réglages du volume
  `agent_config`, modifié depuis le terminal dans le navigateur de Hostinger.
- **Il faut l'image publiée** `ghcr.io/robinalexandre/lineup:1`, dès la première version
  (1.0.0).

**Testé le 2026-12-08** sans Hostinger : le même fichier lancé par `docker compose up` sur
un Ubuntu 24.04 tout neuf avec Docker seulement, l'image construite sur place sous son nom
publié, Pebble à la place de Let's Encrypt (une ligne ajoutée aux règles de Caddy pour lui
faire confiance). Le code n'est apparu que dans le journal de `setup`, un certificat pour
l'adresse IP est venu, un redémarrage a donné un nouveau code, Chromium a passé chaque
étape (la page ne proposait ni l'abonnement ni Ollama), l'agent a démarré avec le jeton
créé par le `warden` (`.env` en `root:10001` 640), et **J'ai fini** a laissé `/setup`
répondre 404 avec le volume de la page vide ; après un redémarrage, l'agent a répondu et
les conteneurs d'installation sont restés arrêtés. Pas fait : le Docker Manager de
Hostinger lui-même.

**L'abonnement dans ce parcours, 2026-12-08** : l'image construite avec Claude Code pour
arm64 (0,8 Go, 0,3 Go compressée) a démarré l'agent depuis un fichier de réglages en lecture
seule avec `ENGINE=subscription` et affiché `engine: Claude subscription (...)` ; les
réponses de la page passant par le `warden` jusqu'aux réglages de l'agent, le jeton dans
aucun journal ni aucun autre fichier, par `tests/test_hostinger.py`. Pas fait : un vrai
abonnement Claude qui répond dans ce parcours, amd64.

## La page d'installation

À `https://<l'adresse du serveur>/setup`, en français ou en anglais, sur téléphone ou
ordinateur :

1. **Vous** : le nom de l'assistant, votre prénom, sa langue, votre fuseau horaire.
2. **L'IA** : une clé d'API (Anthropic, OpenAI, Mistral, Gemini, Groq, OpenRouter, avec un
   lien vers l'endroit où chacune se crée), votre **abonnement Claude** (lancez
   `claude setup-token` sur un ordinateur avec un navigateur et collez le jeton, comme dans
   le terminal), un modèle sur le serveur avec Ollama (pas dans le parcours Hostinger), ou
   tout serveur compatible OpenAI.
3. **La maison** : votre ville, cherchée avec Open-Meteo pour la météo et les temps de
   trajet.
4. **Ce qu'il fait** : tout ce que fait Lineup, en dix groupes (ce qu'il apprend de vous,
   où lui parler, mails et agenda, fichiers, maison et voiture, santé et dehors, lieux,
   travail et code, argent, web), chacun avec un interrupteur **Tout activer** et son
   détail replié dessous. Ce qui n'a besoin de rien d'autre s'allume tout de suite ; ce
   qui demande un compte, une clé ou une connexion (une boîte mail, un agenda, un espace
   de stockage, la voiture...) est marqué **à connecter ensuite** et ne bloque jamais
   l'installation. **Suivant** garde les valeurs par défaut, un assistant qui marche : ce
   qu'il apprend de vous (sa mémoire, les rêves de la nuit et vos habitudes, les accords
   permanents), l'app Lineup, les guides, le point avant de partir et les pages web. Le
   jeton du bot Telegram peut se donner ici, ou plus tard.
5. **Associer** : une fois l'agent construit et prêt à répondre, un QR code à scanner avec
   l'app Lineup (un code d'association valable dix minutes, une fois), et un bouton pour
   Lineup sur le web.

Les réponses passent par les étapes de l'assistant d'installation du terminal
(`scripts/setup.py`), donc `.env` est le même que si vous aviez répondu dans un terminal :
écrit en mode 600, lisible par root seulement, jamais réaffiché. Ce qui est à connecter
ensuite est gardé dans `WANTED_FEATURES` ; l'app le liste tant qu'il n'est pas connecté
([hub-api.md](../hub-api.md#26-still-to-connect)). Pour en connecter un : `sudo lineup setup
--terminal`, choisissez **add** : le menu a les mêmes groupes, et ce qui reste à connecter
y est choisi d'avance ([setup.md](setup.md#ensuite-ajoutez-ce-que-vous-voulez)).

**Comment elle reste à vous** ([la conception](../design/one-click-deploy.md#the-setup-page)) :

- **Un code d'installation la verrouille.** Le serveur ne garde que l'empreinte SHA-256 du
  code et compare en temps constant. Les mauvais essais ralentissent une adresse (cinq par
  minute, puis une attente qui grandit, vingt en tout), et beaucoup d'essais venus de
  partout font attendre les mauvais essais dix minutes ; le bon code passe toujours et
  n'est jamais effacé par de mauvais essais, donc personne ne peut gâcher votre
  installation en devinant. Il est créé sur le serveur à son premier démarrage
  (15 caractères, environ 73 bits) et affiché là seulement : la sortie de l'installation,
  la console, `sudo lineup setup-code` (un fichier lisible par root seulement). Ou il est
  créé dans votre navigateur, comme ci-dessus.
- **Une heure**, à partir du premier démarrage de la page, pour la déverrouiller.
- **Une session, une fois.** Le bon code ouvre une session, dans le navigateur qui l'a
  tapé, et il est effacé : il n'ouvre rien d'autre, pas même un second onglet ailleurs (un
  rechargement dans le même navigateur continue). La session dure une heure ; une fois vos
  réponses envoyées, vous avez 30 minutes pour associer l'app, puis la page se ferme. Quand
  vous appuyez sur **J'ai fini** (ou à la fin de l'un ou l'autre délai), `/setup`
  disparaît pour de bon et son conteneur est supprimé.
- **Root ne lui fait pas confiance.** La page tourne sous son propre utilisateur, sans
  privilèges, et écrit dans un seul dossier ; root y prend ses réponses une fois, seulement
  sous forme d'un simple fichier de cet utilisateur, vérifie chaque clé et chaque valeur
  dans une courte liste, et écrit `.env` lui-même, avec le jeton d'API de l'agent qu'il
  crée. Root crée aussi le code d'association de l'app et ne donne à la page que son lien :
  la page n'a jamais le jeton. Rien de ce qu'elle écrit ne peut changer quels conteneurs
  tournent ni comment, ni changer les réponses une fois prises
  ([pourquoi](../design/one-click-deploy.md#root-does-not-trust-the-page)).
- **HTTPS dès le premier démarrage**, par Caddy
  ([compose/deploy.yml](../../compose/deploy.yml), [deploy/Caddyfile](../../deploy/Caddyfile)) :
  sans nom de domaine, Let's Encrypt donne à l'adresse IP du serveur un certificat de six
  jours, renouvelé par Caddy. Le premier prend une minute ou deux : d'ici là, le navigateur
  ne peut pas se connecter.
- **Ses propres règles** : elle ne charge rien d'ailleurs, n'exécute aucun script en ligne,
  ne peut pas être mise dans un cadre, n'accepte d'écritures que d'elle-même (un cookie de
  session et un jeton CSRF à chaque fois), et ne journalise aucune requête. Rien de ce qui
  est tapé dessus n'apparaît jamais dans un journal ; la seule ligne qui contient un secret
  est le code d'installation créé sur le serveur, exprès, pour qui contrôle le serveur.

**Fermée ?** Après l'heure : `sudo lineup setup --new-code`, ou redémarrez le serveur
depuis le panneau de l'hébergeur et lisez le nouveau code sur sa console.

**Un nom plutôt qu'une adresse IP** : faites pointer un enregistrement DNS vers le serveur,
et mettez `LINEUP_ADDRESS=<le nom>` dans la cloud config (ou dans
`/etc/lineup/lineup.conf`, puis `sudo lineup setup`).

**Un serveur à la maison** (derrière une box, ou toute adresse privée : `192.168.x.x`,
`10.x.x.x`, une adresse Tailscale `100.x.x.x`) : aucun certificat public ne peut le nommer,
donc la page de configuration ne peut pas s'y ouvrir, et l'installation le dit au lieu de
vous faire attendre. Caddy continue d'essayer et le navigateur affiche une erreur TLS, pas
un avertissement de certificat. Donnez-lui un nom public dont votre box redirige les ports
80 et 443 vers lui, ou répondez aux questions dans un terminal, `sudo lineup setup
--terminal`, en choisissant Tailscale ou un tunnel pour que votre téléphone le joigne
([setup.md](setup.md#4-joindre-lagent)).

## Ce qu'elle fait

[deploy/install.sh](../../deploy/install.sh), dans l'ordre ; relancé, il ne change rien de
ce qui est déjà là :

1. S'arrête s'il ne tourne pas en root sur Debian ou Ubuntu.
2. Installe `curl`, `git`, `python3` et les certificats s'il en manque un.
3. Installe Docker avec le script de Docker lui-même ([get.docker.com](https://get.docker.com)),
   si `docker compose` n'est pas encore là, depuis un dossier temporaire à lui.
4. Ajoute un fichier de swap de 2 Go sur un serveur avec moins de 3,5 Go de mémoire et
   sans swap.
5. Clone le code dans `/opt/lineup` (`main`, ou la version que vous indiquez).
6. Trouve l'adresse du serveur (celle avec laquelle il sort), sauf si vous en avez donné
   une.
7. Installe la commande `lineup` (`/usr/local/bin/lineup`), un message à la connexion tant
   que l'installation n'est pas finie, `lineup.service`, qui démarre Lineup à chaque
   démarrage, et `lineup-apply.path`, qui prend les réponses de la page d'installation.
8. Ouvre la page d'installation : Caddy et la page, dans un simple conteneur Python avec le
   code monté en lecture seule, pour qu'elle s'ouvre en quelques secondes pendant que
   l'image de l'agent se construit plus tard.

Quand la page a les réponses, `lineup apply` les met dans `/opt/lineup/.env`, construit
l'agent et le démarre derrière le même Caddy ; quand l'installation est finie, il supprime
la page.

Rien d'autre n'est changé : aucun utilisateur ajouté, aucune règle de pare-feu, aucun
réglage SSH.

Les réglages, dans l'environnement ou dans `/etc/lineup/install.env` :

| Réglage | Par défaut | |
|---|---|---|
| `LINEUP_DIR` | `/opt/lineup` | Où vont le code et `.env`. |
| `LINEUP_REF` | `main` | Une branche ou une version (`v1.2.3`). |
| `LINEUP_REPO` | celui du projet | Votre propre copie du dépôt. |
| `LINEUP_SWAP` | `2G` | La taille du fichier de swap ; `0` pour aucun. |
| `LINEUP_ADDRESS` | son IPv4 | Le nom ou l'adresse IP pour lesquels sont le certificat et la page. |
| `LINEUP_SETUP_HASH` | aucun | L'empreinte SHA-256 d'un secret d'installation créé ailleurs ; aucun : un code créé sur le serveur. |
| `ACME_CA` | Let's Encrypt | Un autre annuaire ACME (une autorité de test). |

## La commande lineup

En root (`sudo lineup ...`) :

| Commande | Fait |
|---|---|
| `lineup setup` | Ouvre la page d'installation pour une heure (ou dit que c'est déjà installé). |
| `lineup setup --new-code` | La même chose avec un nouveau code : l'ancien ne marche plus, ses essais et son heure sont oubliés. |
| `lineup setup-code` | Le code créé sur ce serveur, tant que la page est ouverte. |
| `lineup setup-close` | Ferme la page d'installation tout de suite ; fait tout seul 30 minutes après l'envoi de vos réponses. |
| `lineup setup --reopen` | Sur un serveur déjà installé : la page à nouveau, depuis le début, avec un nouveau code ; le `.env` actuel est mis de côté sous `.env.before-reopen-<date>`. La seule façon de faire prendre les réponses de la page une seconde fois. |
| `lineup setup --terminal` | Les questions de [setup.md](setup.md) ici à la place (`scripts/setup.py`), puis construit et démarre l'agent. Relancé : ajouter des fonctions, ou tout recommencer. |
| `lineup status` | Ce qui tourne, et si l'agent répond. |
| `lineup logs` | Le journal de l'agent, au fil de l'eau (Ctrl-C pour arrêter). |
| `lineup diagnose` | Un fichier à transmettre en cas de blocage (ci-dessous), dans `/root`, lisible par root seulement. |
| `lineup start`, `lineup stop` | Le démarrer ou l'arrêter. |
| `lineup update` | Récupère le code le plus récent de la branche, reconstruit, redémarre. Sur une version, `git -C /opt/lineup checkout v1.2.3` d'abord. |

Tout le reste marche comme dans [setup.md](setup.md) : `cd /opt/lineup` puis
`scripts/dc`, `python3 scripts/setup.py`, les commandes de la documentation.

**Au démarrage**, `lineup.service` lance `lineup start --boot` dès que Docker tourne : les
conteneurs reviennent ; un serveur pas encore installé rouvre sa page, avec un nouveau code
sur sa console.

**En cas de blocage**, `sudo lineup diagnose` écrit un diagnostic à envoyer à qui vous aide
([scripts/diagnose.py](../../scripts/diagnose.py)) ; quand le démarrage échoue pendant
l'installation, la page d'installation propose le même fichier en téléchargement. Il dit ce
qui tourne (la machine, les versions, les conteneurs), le nom de chaque réglage avec une
valeur seulement pour les choix (le fournisseur, le modèle, activé ou non), les fonctions
(ce que l'agent sert maintenant, et pour chacune si c'est l'interrupteur de l'app dans
`features.json` ou `.env` qui décide), et les lignes du journal qui disent comment il
tourne : erreurs, avertissements, ce qui est activé ou non, et les lignes de Caddy sur son
certificat (ce qui a échoué, auprès de quelle autorité, quand il réessaie). Aucun secret,
par construction : aucune valeur de `.env` n'est montrée, les journaux ne gardent aucune
ligne sur ce que l'assistant a lu ou ce qu'on lui a dit, et ce qui reste perd tout ce qui
ressemble à une clé ou un jeton, les adresses e-mail, IP et matérielles (MAC), les
paramètres des URL et tout ce qui est entre guillemets (sauf dans les erreurs de
certificat de Caddy, qui ne contiennent les mots de personne) ; l'heure des lignes du
journal reste. C'est du texte brut : lisez-le avant de l'envoyer.

**Pour le retirer** : `sudo lineup stop`, `sudo systemctl disable lineup.service
lineup-apply.path`, puis supprimez `/opt/lineup`, `/etc/lineup`, `/var/lib/lineup`,
`/usr/local/bin/lineup`, `/etc/systemd/system/lineup*` et `/etc/update-motd.d/99-lineup`.
Les données restent dans les volumes de Docker (`docker volume ls`) jusqu'à ce que vous
les supprimiez.

**`intelligent-home-agent` dans les listes de Docker** (conteneurs, volumes, image) : c'est
le nom du projet Compose d'avant que le projet s'appelle Lineup
([docker-compose.yml](../../docker-compose.yml)). Il reste, car le renommer laisserait les
données de chaque serveur existant dans des volumes sous l'ancien nom.

## Testé

**Le 2026-12-08**, dans un Ubuntu 24.04 (arm64) tout neuf avec systemd comme premier
processus, un conteneur privilégié sur un Mac jouant le rôle d'un nouveau serveur :

- L'installation lancée comme une cloud config la lance (sans terminal), puis
  `lineup setup --terminal` rempli (un faux serveur de modèle sur la machine, aucun
  fournisseur de modèle appelé) : l'agent construit, démarré, répondant à `/health` et à
  un `/v1/ask` ; après un redémarrage, il est revenu tout seul.
- L'installation avec `LINEUP_SETUP_HASH` et `ACME_CA` pointant vers
  [Pebble](https://github.com/letsencrypt/pebble), l'autorité de test de Let's Encrypt,
  sur le même réseau : Caddy a obtenu un certificat de six jours pour l'adresse IP nue du
  serveur (le profil `shortlived`) et a servi la page avec. Chromium, par un proxy sur ce
  réseau, a ouvert `/setup#<secret>` et passé chaque étape ; l'agent a été construit et
  démarré par `lineup-apply.path`, le QR code a montré un lien d'association créé par root,
  et **J'ai fini** a supprimé la page. Puis, en root sur le serveur : `.env` en mode 600
  avec le jeton créé par root, `status/` en `root:10001` 750 ; un second `apply.env` déposé
  sous l'utilisateur de la page a été refusé et journalisé, `.env` inchangé ; la minuterie
  de fermeture était posée ; un code d'association demandé après la fenêtre a été refusé ;
  `lineup setup-close` n'a laissé aucun `drop/` ; `/setup` a répondu 404. Puis un
  redémarrage, et l'agent a de nouveau répondu.
- Les règles de la page (le code, les essais, l'heure, CSRF, l'usage unique, rien laissé
  ouvert, rien de tapé dans un journal) par `tests/test_setup_web.py`, et ses QR codes
  comparés à la bibliothèque `qrcode`.

Pas fait : la vraie cloud-init d'un hébergeur, Let's Encrypt lui-même (Pebble le remplace ;
faire confiance au HTTPS de Pebble a été la seule ligne ajoutée au Caddyfile pour le test),
Debian, une machine de moins de 3,5 Go, `lineup update`, un téléphone scannant le QR code
dans l'app Lineup.
