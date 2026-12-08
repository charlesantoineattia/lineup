---
source: docs/knowledge.md
source-sha256: 78b0a07eef3b1e394189469d0c4a259a2191b865fccbcfc0ab528bbb9db66d59
---

# Base de connaissances

| | |
|---|---|
| **Ce que ça fait** | Cherche dans vos propres notes Markdown (par les mots, par le sens, par les liens) avant que l'assistant dise qu'il ne sait pas. |
| **Ce qu'il vous faut** | Docker, un dépôt GitHub avec un dossier `knowledge/` de notes, un jeton qui peut le lire, `compose/kb.yml`. |
| **Réglages** | `KB_REPO`, `KB_GITHUB_TOKEN`, `KB_TOKEN` (`KB_URL` est fixé par le fichier Compose) ; l'élément `knowledge` de l'assistant d'installation. |
| **Vérifier que ça marche** | `scripts/dc logs -f kb` affiche `index ready` et `recall` figure parmi les outils du journal de démarrage ; demandez-lui ce qu'il sait d'une chose que vous avez notée. |
| **Vérifié** | Pas encore essayé avec le vrai service : seulement la suite de tests, avec des services simulés. `compose/kb.yml` n'a pas été démarré. |

<img src="../images/knowledge-map-dark.webp" width="720" alt="La carte des connaissances dans l'app web Lineup : les notes en points regroupés par sujet, les groupes listés à côté.">
<img src="../images/knowledge-search.webp" width="720" alt="La recherche de l'app web Lineup : une note et une session de code trouvées par un seul mot.">

L'assistant peut chercher dans vos propres notes avant de dire qu'il ne sait pas : ce que
vous avez décidé, comment vos projets, vos serveurs et vos outils sont installés, des
personnes et des entreprises, les leçons de vos sessions de code.

```
your notes (Markdown in a GitHub repository) ──git pull every 5 min──► kb container
you ─► agent ─ recall / related_notes / read_note ─────────────────────► its index
                                                              (text, meaning, links)
```

L'index est l'outil `kb` du
[claude-code-kit](https://github.com/robinalexandre/claude-code-kit/tree/main/skills/kb)
public, construit à partir de ce dépôt par `compose/kb.yml`. Il indexe les notes de trois
façons : le texte intégral, sans tenir compte des accents, des représentations du sens
multilingues calculées sur place (rien n'est envoyé à un fournisseur de modèle), et le
graphe des `[[links]]` entre les notes.

## D'où viennent les notes

N'importe quel dépôt GitHub avec un dossier `knowledge/` de notes Markdown convient. Deux
façons de le remplir :

- **À la main** : un fichier par note, avec un court en-tête.

  ```markdown
  ---
  title: Where the backups go
  type: fact          # fact, decision, howto, reference, event, person, project, feedback, user
  trust: user         # user: you said it. agent: an assistant concluded it. third-party: someone else wrote it.
  topics: [backups, nas]
  ---

  Nightly to the NAS, weekly to the cloud bucket. See [[restore-procedure]].
  ```

- **Avec claude-code-kit**, si vous utilisez Claude Code : sa synchronisation de
  configuration garde un dépôt privé de vos réglages et de vos notes sur tous vos
  ordinateurs, et son skill `kb` tire chaque matin des notes de vos sessions de code
  (`kb curate`). Pointez `KB_REPO` vers ce dépôt et l'assistant sait ce que votre
  assistant de code a appris. Installez-le en suivant le README du kit ; rien d'autre
  n'est nécessaire du côté de l'agent.

## Installation

L'assistant d'installation (`scripts/setup.py`) la propose sous le nom `knowledge` dans
son menu, avec Docker. À la main, dans `.env` :

```bash
COMPOSE_PATH_SEPARATOR=:
COMPOSE_FILE=docker-compose.yml:compose/kb.yml      # after the files you already have
KB_REPO=you/your-notes                               # owner/repo
KB_GITHUB_TOKEN=github_pat_...                       # fine-grained, Contents: read on that repository
KB_TOKEN=...                                         # python3 -c "import secrets; print(secrets.token_urlsafe(32))"
```

Puis `scripts/dc up -d --build`. Le premier démarrage copie les notes et télécharge le
modèle qui calcule le sens (environ 500 Mo, gardé sur le volume) ; `scripts/dc logs -f kb`
affiche `index ready`. Demandez à l'assistant ce qu'il sait d'une chose que vous avez
notée.

L'index n'est qu'un cache : supprimer le volume `kb_data` ne fait perdre que quelques
minutes de reconstruction. Sans Docker, lancez vous-même `kb serve` depuis le kit et
réglez `KB_URL` et `KB_TOKEN`.

## Confiance

- Les outils de l'assistant ne font que lire les notes. Elles sont écrites par vous ou
  par vos outils, et arrivent au conteneur par le dépôt.
- `recall` laisse de côté les notes `trust: third-party` sauf si on les lui demande, et
  la demande compte alors comme ayant lu le contenu de quelqu'un d'autre, comme après un
  mail : la commande de la maison et la recherche web sont coupées pour le reste de la
  demande.
- Une note écrite par le curateur du kit est montrée à l'assistant avec
  `written_by: curator` : la lecture d'une session de code par un modèle, à peser, pas
  votre parole.
- Le conteneur a son propre jeton GitHub, en lecture seule sur les notes, et aucun des
  secrets de l'agent. L'agent le joint avec `KB_TOKEN`, sur un réseau interne sans
  aucune sortie.
