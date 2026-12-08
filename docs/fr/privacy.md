---
source: docs/privacy.md
source-sha256: e83f600245a31e1c09b943874bd217882a1a153d8d963575f589b8bddbb6669b
---

# Politique de confidentialité de l'app Lineup

*Cette politique couvre l'app Lineup pour iPhone et Mac telle que publiée sur l'App Store,
et ce site. Son éditeur est le vendeur indiqué sur la page App Store de l'app. Dernière
modification : décembre 2026.*

## En bref

- Lineup n'a pas de compte chez nous, pas de mesure d'audience, pas de publicité, aucun
  suivi et aucun code tiers qui collecte quoi que ce soit.
- Lineup parle à un seul serveur : votre hub, le serveur que vous hébergez vous-même et
  avec lequel vous appairez l'app. Nous, l'éditeur, n'avons aucun accès à votre hub ni à ce
  qu'il contient.
- Votre hub peut transmettre ce que vous lui demandez aux services que vous y avez
  configurés, comme le fournisseur de modèle d'IA que vous avez choisi. Cela se passe sur
  votre serveur, avec vos comptes.
- La démo (« Essayer la démo » sur le premier écran) tourne sur des données d'exemple
  intégrées à l'app et n'envoie rien nulle part.

## Ce que l'app envoie, et où

Tout ce que Lineup affiche et tout ce que vous y écrivez circule uniquement entre l'app et
votre hub : rappels, notes, pull requests et leurs vérifications, sessions de code, séances,
recettes, repas et leurs photos, messages vocaux, discussions avec votre assistant, les
lieux que vous choisissez et, seulement si vous l'activez, votre position près de ces lieux.

- **Appairage** : votre hub donne à l'app un jeton, gardé dans le trousseau de votre
  appareil. Désappairer (Réglages › À propos › Désappairer cet appareil) efface le jeton, la
  copie hors ligne de l'app et tout ce qui attendait d'être envoyé.
- **Copie hors ligne** : l'app garde sur votre appareil les dernières données reçues, pour
  les afficher sans connexion.
- **Rien d'autre** : l'app n'a aucun autre serveur à appeler. Sa seule bibliothèque hors des
  frameworks d'Apple est l'analyseur Markdown open source d'Apple, qui tourne sur l'appareil.
  Les rapports de plantage n'arrivent à l'éditeur que si vous avez choisi de les partager
  avec les développeurs dans les réglages de votre appareil, et passent par Apple.

## Ce que votre hub en fait

Votre hub est un logiciel que vous faites tourner et que vous configurez. Ce qu'il garde,
combien de temps, et quels services il appelle dépendent de vous :

- **Le modèle d'IA** : votre hub envoie vos questions, et le contenu dont elles ont besoin,
  au fournisseur de modèle avec lequel vous l'avez configuré (par exemple Anthropic, OpenAI
  ou Mistral), ou à un modèle qui tourne sur votre propre machine. Lineup ne parle jamais
  elle-même à un fournisseur de modèle.
- **Les services que vous connectez** : GitHub, votre messagerie et votre agenda, vos
  appareils de la maison et d'autres reçoivent ce qu'il faut pour faire ce que vous demandez.
- **Les noms de lieux** : si votre hub est réglé pour nommer les lieux, il envoie une position
  hors de vos lieux enregistrés au service de cartes qu'il utilise.

La documentation du projet dit ce que chaque fonction envoie et où
([settings.md](../settings.md) liste chaque réglage).

## Notifications

Apple ne livre des notifications à l'app de l'App Store que si elles sont signées avec la
clé de notifications de l'éditeur, que votre hub n'a pas. Aujourd'hui aucun relais de
notifications ne tourne pour l'app publiée : elle ne reçoit donc pas de notifications de
votre hub, et se met à jour quand vous l'ouvrez, et en arrière-plan quand le système le
permet.

Si un relais est proposé plus tard, cette section dira précisément ce qu'il reçoit et
garde avant qu'il soit mis en service. Tel qu'il est conçu, il ne recevrait qu'une alerte
générique, un nombre pour la pastille et une référence opaque, jamais un titre ni un texte,
et ne garderait qu'une empreinte (hash) du jeton de notifications de votre appareil
([hub.md](hub.md#notifications-push)).

## Autorisations que l'app peut demander

Toutes sont facultatives, demandées seulement quand vous utilisez la fonction, et
modifiables à tout moment dans les réglages de votre appareil.

- **Notifications et alarmes** : pour afficher ce que votre hub envoie et faire sonner vos
  minuteurs.
- **Appareil photo** : pour photographier un repas et scanner un QR code d'appairage.
- **Photos** : pour joindre une photo à un repas.
- **Micro** : pour enregistrer un message vocal pour votre assistant. L'enregistrement ne
  va qu'à votre hub.
- **Face ID ou Touch ID** : pour verrouiller des parties de l'app. La vérification se fait
  sur votre appareil.
- **Position** : désactivée par défaut. Une fois activée, l'app prévient votre hub quand
  vous arrivez à un des lieux choisis ou le quittez, et à peu près où vous êtes. Elle ne suit
  jamais votre trajet.
- **Réseau local** : pour joindre votre hub quand il tourne chez vous, sur votre réseau.

## La démo

« Essayer la démo » sur le premier écran ouvre l'app sur des données d'exemple intégrées :
des noms, des lieux et des éléments fictifs. Rien de ce que vous faites dans la démo n'est
envoyé. Quitter la démo l'efface.

## Ce site

Ce site ne pose aucun cookie et ne charge rien depuis ailleurs. Son serveur web tient un
journal d'accès ordinaire (adresse, heure, page demandée, réponse) pour faire tourner le
site ; les pages dont le chemin contient l'adresse d'un hub ne sont pas journalisées.

## Enfants

Lineup ne s'adresse pas aux enfants de moins de 13 ans.

## Vos droits et contact

Nous ne détenons aucune donnée sur vous en tant qu'utilisateur de l'app. Vos données sont
sur vos appareils et sur votre hub, où vous pouvez les lire, les exporter et les effacer.

Pour toute question sur cette politique, ouvrez une issue sur le dépôt du projet :
[github.com/robinalexandre/lineup/issues](https://github.com/robinalexandre/lineup/issues).
Pour ce que vous préférez ne pas écrire en public, utilisez le formulaire privé de
[SECURITY.md](../../SECURITY.md) ; seul le mainteneur le lit. Si vous vivez dans l'Union
européenne, vous pouvez aussi saisir votre autorité de protection des données (la CNIL en
France).

## Modifications

Quand cette politique change, la nouvelle version est publiée à cette adresse avec sa date,
et l'historique du dépôt garde chacune des précédentes.
