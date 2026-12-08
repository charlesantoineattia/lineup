---
source: docs/investments.md
source-sha256: c4a1c1849a346299ec694f7734fbdabd8c0b302fdfec881ad07901b0cce0c44e
---

# Placements

| | |
|---|---|
| **Ce que ça fait** | Lit vos placements chez un courtier, en lecture seule : positions, plus-values latentes, liquidités, l'historique de la valeur et le gain sur une période, transactions. Jamais un ordre, un virement sortant ni aucun changement. Trade Republic est le premier courtier pris en charge. |
| **Ce qu'il vous faut** | Un compte Trade Republic et son app sur votre téléphone (chaque connexion y est confirmée), et l'extra `investments` : [pytr](https://github.com/pytr-org/pytr), qui parle à l'API web privée de Trade Republic. |
| **Réglages** | `TRADE_REPUBLIC_PHONE`, `TRADE_REPUBLIC_PIN`, `TRADE_REPUBLIC_SESSION_KEY`, `TRADE_REPUBLIC_WAF` ; `EXTRAS` avec `investments` ; l'élément `investments` de l'assistant d'installation. |
| **Vérifier que ça marche** | `get_trade_republic_portfolio` figure parmi les outils du journal de démarrage ; demandez « connecte Trade Republic », confirmez dans l'app, puis « où en sont mes placements ? ». |
| **Vérifié** | Repris d'un déploiement privé. Depuis ce dépôt, il n'a tourné qu'avec des réponses simulées (un faux client pytr), jamais avec un vrai compte ; la protection en lecture seule a été testée sur le vrai client de pytr, hors ligne. |

« Où en sont mes placements ? », « combien j'ai gagné ce mois-ci ? », « qu'est-ce que j'ai
acheté dernièrement ? » : avec une connexion Trade Republic, l'agent lit votre compte et
répond avec quelques chiffres arrondis et la tendance.

```bash
EXTRAS=documents,investments          # without Docker: pip install ".[investments]"
TRADE_REPUBLIC_PHONE=+4915100000000   # the login's phone number, international
TRADE_REPUBLIC_PIN=0000               # its 4-digit PIN
TRADE_REPUBLIC_SESSION_KEY=...        # optional, below
```

Téléphone et code PIN vides (par défaut) : aucun outil, et rien dans le prompt. S'ils sont
réglés mais que l'extra manque, le journal de démarrage dit quel extra installer et la
fonction reste éteinte. `scripts/setup.py` vous les demande quand vous choisissez
`investments` dans son menu.

## Une API non officielle

**Trade Republic ne publie aucune API pour cela.** pytr, un projet communautaire, parle à
celle qu'utilise l'app web de Trade Republic. Cela veut dire :

- elle est non officielle et sans support : Trade Republic peut la changer à n'importe
  quelle mise à jour, et les outils échouent alors jusqu'à ce que pytr suive. L'extra est
  figé sur une version de pytr pour cette raison ;
- s'en servir n'est peut-être pas permis par les conditions de votre compte : lisez-les, et
  laissez la fonction éteinte en cas de doute ;
- votre numéro de téléphone et votre code PIN sont envoyés à la connexion de Trade Republic
  (et seulement là). Ils ne sont jamais journalisés, jamais écrits sur le disque, jamais
  affichés dans une erreur.

## Connexion

1. Réglez `TRADE_REPUBLIC_PHONE` et `TRADE_REPUBLIC_PIN` dans `.env` sur le serveur, jamais
   dans un dépôt.
2. Si vous voulez, réglez `TRADE_REPUBLIC_SESSION_KEY` pour garder la session d'un
   redémarrage à l'autre, chiffrée dans `DATA_DIR/trade-republic.session` (mode 600).
   L'assistant d'installation en crée une ; à la main :
   `python3 -c "import base64, secrets; print(base64.urlsafe_b64encode(secrets.token_bytes(32)).decode())"`.
   Sans elle, la session ne vit qu'en mémoire, et chaque redémarrage demande une nouvelle
   connexion.
3. Redémarrez, puis demandez à l'assistant de connecter Trade Republic : confirmez la
   demande dans l'app Trade Republic sur votre téléphone (ou donnez-lui le code de
   l'application d'authentification si votre compte en utilise une). L'assistant attend un
   peu votre confirmation, puis poursuit ce que vous avez demandé.

La session web se renouvelle d'elle-même toutes les quelques minutes. Quand Trade Republic
cesse de la renouveler, ou que la connexion n'a pas été confirmée à temps, les outils
répondent qu'il faut refaire la connexion et l'assistant vous le dit en une phrase. Une
tâche qui tourne toute seule ne lance jamais de connexion : vous seul, devant votre
téléphone, pouvez en confirmer une.

Si la connexion répond HTTP 405 (le pare-feu de Trade Republic), réglez
`TRADE_REPUBLIC_WAF=awswaf` : pytr résout alors lui-même le défi du pare-feu (une empreinte
de navigateur et une preuve de travail, envoyées seulement au service de défi d'AWS).

## Les outils

| Outil | Ce qu'il donne |
|---|---|
| `get_trade_republic_portfolio` | Chaque position (nom, ISIN, quantité, prix d'achat moyen, cours actuel, valeur, plus-value latente en euros et en pourcentage), les totaux, les liquidités, le total en euros. |
| `get_trade_republic_portfolio_history` | Sur `1d`, `5d`, `1m`, `6m`, `1y` ou `max` : le gain de la période calculé par Trade Republic (tel que le montre le graphique de son app), la valeur de départ, de fin, la plus haute, la plus basse et quelques points. |
| `get_trade_republic_transactions` | Achats, ventes, plans d'épargne, dividendes, intérêts, dépôts, retraits et paiements par carte, du plus récent au plus ancien : 90 jours et 50 lignes par défaut, 200 au plus. |
| `trade_republic_login` | Lance la connexion (confirmée dans l'app), ou la termine avec un code d'application d'authentification. |

Les montants sont en euros, comme Trade Republic tient ses comptes.

## Ce que l'agent peut faire et ne peut pas faire

- **Lecture seule, imposée dans le code, sans faire confiance à pytr.** Le client de pytr
  peut aussi passer des ordres, retirer des liquidités et modifier des plans d'épargne.
  `tools/trade_republic.py` l'enveloppe pour que seuls les abonnements de lecture dont il a
  besoin (portefeuille, liquidités, instruments, cours, transactions) soient envoyés, que
  seules des requêtes GET vers l'API de Trade Republic elle-même passent en HTTP (plus les
  deux appels de connexion), et que les appels de pytr pour les retraits et les frais
  soient remplacés par un refus. Un ordre, un retrait, un plan d'épargne, une alerte de
  cours ou un changement de liste de suivi est refusé avant que quoi que ce soit ne sorte,
  quoi que demande le modèle.
- **Votre compte, ce sont vos données.** Après l'une de ces lectures, la demande n'ouvre
  aucun nouveau site de son propre choix et une recherche sur le web attend votre accord,
  pour qu'aucun chiffre ne puisse sortir dans une recherche ou une adresse.
- **Les transactions, ce sont les mots des autres.** Un paiement par carte ou un virement
  porte des noms et des libellés écrits par d'autres : lire les transactions
  fait de la demande une demande qui a lu un contenu extérieur (un mail, une page web…),
  dite *non sûre*, et toute écriture qui suit attend votre accord.
- **Les secrets.** Le numéro de téléphone et le code PIN restent dans `.env` ; le journal
  propre à pytr est réduit au silence (en mode débogage, il note le jeton du pare-feu et
  les réponses brutes). Seuls les cookies de la session sont gardés, et seulement chiffrés
  avec votre clé.

## Un autre courtier

Trade Republic est le premier. Un autre courtier, c'est un module à côté de
`tools/trade_republic.py` : son propre bloc de réglages dans `config.py` (éteint par
défaut), des outils en lecture seule de la même forme avec les mêmes indicateurs
(`taints` sur ce qui porte les mots des autres, `ctx.account_read` à chaque lecture), un
domaine dans `tools/capabilities.py`, et une section sur cette page. Une bibliothèque non
officielle va dans un extra optionnel.
