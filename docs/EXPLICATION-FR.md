# RGF21 : explication complète du projet

*Rafael Gonçalves Fernandes, BTS Cloud Computing (Luxembourg)*

Ce document explique tout le projet pour le jury : ce que fait chaque partie, **ce que j'ai réalisé**, **pourquoi j'ai
fait chaque choix technique**, les compétences du BTS que cela montre, les vrais problèmes rencontrés en production et
ce que j'ai appris. Version anglaise : [EXPLANATION-EN.md](EXPLANATION-EN.md). Références techniques :
[ARCHITECTURE.md](ARCHITECTURE.md), [SECURITY.md](SECURITY.md).

---

## Sommaire

1. [Le projet en une minute](#1-le-projet-en-une-minute)
2. [Les quatre parties](#2-les-quatre-parties)
3. [Comment tout est relié](#3-comment-tout-est-relié)
4. [Mes choix et pourquoi](#4-mes-choix-et-pourquoi)
5. [Compétences du BTS mobilisées](#5-compétences-du-bts-mobilisées)
6. [Problèmes résolus](#6-problèmes-résolus)
7. [Ce que j'ai appris](#7-ce-que-jai-appris)
8. [Limites et suite du projet](#8-limites-et-suite-du-projet)
9. [Pitch oral de 2 minutes](#9-pitch-oral-de-2-minutes)
10. [Questions probables du jury et réponses](#10-questions-probables-du-jury-et-réponses)
11. [Glossaire](#11-glossaire)

---

## 1. Le projet en une minute

**RGF21** est une application Windows pour les joueurs qui applique en un clic des réglages de performance et de
réactivité (carte graphique, priorité des jeux, souris/clavier, alimentation, réseau, confidentialité…) et qui peut
annuler chaque changement. C'est un vrai produit avec un vrai site public, [rgf21.com](https://rgf21.com) : une version
gratuite (44 réglages) et un abonnement **Premium** payant (10 $ par mois, 25 $ pour 3 mois ou 75 $ par an) qui
débloque 197 réglages au total.

Autour de l'application, j'ai conçu, déployé et j'exploite une **infrastructure cloud complète** sur mon propre serveur Linux :

- un **site web** avec « Se connecter avec Discord » et le paiement par **Stripe**,
- une **API** qui vérifie les licences et envoie le contenu payant chiffré,
- un **bot Discord** qui gère la communauté (rôle Premium, tickets, ventes, annonces, protection),
- l'**infrastructure** : VPS, DNS, pare-feu, reverse proxy, certificats TLS, service systemd, déploiements.

Le projet s'appelait au départ « Cali Tweaks » ; je l'ai renommé **RGF21** pour qu'il corresponde au nom de domaine.

## 2. Les quatre parties

### 2.1 L'application Windows (`app/rgf21.cmd`)

- Un seul fichier. Les premières lignes sont un script batch qui lance **PowerShell** ; le reste est du code PowerShell
  avec une interface **WPF** (le framework graphique de Windows). L'utilisateur double-clique, accepte la demande
  administrateur, et c'est tout.
- Chaque interrupteur lit l'**état réel** du PC (valeurs du registre, services, tâches planifiées, réglages
  d'alimentation, profil NVIDIA…). Les changements restent *en attente* jusqu'au clic sur **Appliquer**. Un **point de
  restauration** est créé avant, les valeurs d'origine sont sauvegardées, et désactiver un interrupteur remet la valeur
  par défaut de Windows.
- Au démarrage, l'utilisateur se connecte avec **Discord**. L'application télécharge alors son catalogue de réglages
  depuis le serveur (pack gratuit) et, s'il est Premium, le pack Premium. Si le serveur est injoignable, un écran hors
  ligne permet quand même de tout annuler ou d'ouvrir la Restauration du système.
- **Ce que j'ai fait** : l'interface, le moteur de réglages (appliquer/détecter/annuler), le système d'annulation, la
  connexion Discord sur un port local, la fonction d'empreinte matérielle, la vérification des jetons et le
  téléchargement sécurisé des packs.

### 2.2 Le lanceur `RGF21.exe` (`app/launcher/`)

- Un petit programme **C#** pour .NET Framework 4.8 (déjà installé sur tous les Windows 10/11).
- À chaque démarrage, il demande à `rgf21.com/api/version` s'il existe une nouvelle version. Il la télécharge, vérifie
  l'**empreinte SHA-256** et la **signature RSA**, l'installe par un renommage atomique, puis lance l'application. Il peut
  aussi se **mettre à jour lui-même**. Hors ligne, il lance simplement la copie installée.
- **Pourquoi** : les utilisateurs reçoivent les mises à jour automatiquement sans devoir faire confiance au réseau :
  même si quelqu'un remplaçait le fichier en route, la signature ne correspondrait plus et il serait refusé.
- Je le compile et le teste sous **Linux** avec le SDK .NET 8 ; ses tests utilisent des fichiers **signés par le code
  du serveur lui-même**, ce qui prouve que les deux côtés sont compatibles.

### 2.3 Le serveur (`server/`) : site + API + paiements

Un seul processus **Node.js 22** avec **Express 5** :

- **Site web** rgf21.com : pages générées côté serveur (pas besoin de React), tarifs, page compte, journal des versions
  lu dans les vrais fichiers de release, page d'état, pages légales et un guide pas à pas d'**installation propre de
  Windows**.
- **Connexion avec Discord** (OAuth2) : l'utilisateur prouve son identité avec son compte Discord ; je ne gère jamais de
  mot de passe.
- **Stripe Checkout** : la page de paiement est hébergée par Stripe, donc les données de carte ne passent jamais par mon serveur.
- **Webhook Stripe** : Stripe appelle mon serveur après chaque paiement, renouvellement, annulation ou remboursement.
  C'est la **seule** chose qui donne du temps Premium : +31 jours (mensuel), +92 (3 mois), +366 (annuel), ajoutés au
  temps restant.
- **API de licence** pour l'application : `/api/premium/verify` (verrou matériel + jeton signé), `/api/premium/pack`
  (contenu Premium chiffré), `/api/premium/undo`, `/api/free/pack`.
- **Base de données** : **SQLite** (un seul fichier) avec les utilisateurs, les paiements, les événements Stripe déjà
  traités, les tickets, les parrainages et un journal de chaque téléchargement de pack.

### 2.4 Le bot et le serveur Discord

Le même processus Node fait tourner un bot **discord.js** :

- Donne et retire automatiquement le **rôle Premium** (paiement, remboursement, expiration), avec une vérification de
  sécurité (« sweep ») toutes les heures.
- Commandes : `/premium` (acheter depuis Discord), `/status`, `/manage` (portail client Stripe), `/resetpc`,
  `/referral`, et des outils pour le staff.
- **Tickets de support** (bouton → formulaire → salon privé → transcription à la fermeture), **validation du
  règlement**, **#vouches** (1 avis par membre toutes les 24 h).
- **Flux pour le staff** : `#sales` (chaque achat/renouvellement/remboursement/annulation), `#staff-updates`
  (changements exacts et déploiements).
- `#updates` public : un résumé par jour à 20 h (heure du Luxembourg), seulement s'il y a eu un changement.
- Les nouveaux posts du compte **X (Twitter)** de RGF21 sont annoncés dans `#announcements`.
- **Anti-nuke** : si un compte supprime soudain des salons ou des rôles, bannit en masse ou ajoute des bots, le bot lui
  retire ses rôles, annule les dégâts qu'il peut et prévient le propriétaire.
- **Parrainage** : l'ami parrainé a 10 % de réduction sur son premier paiement ; le parrain gagne 30 jours gratuits une
  seule fois (repris si l'ami est remboursé).

### 2.5 L'infrastructure

| Élément | Ce que j'ai mis en place |
|---|---|
| Serveur | VPS Contabo, **Ubuntu 24.04 LTS** |
| Accès | SSH par clé uniquement (mots de passe désactivés), **fail2ban**, mises à jour de sécurité automatiques |
| Pare-feu | **ufw** : tout refuser en entrée sauf SSH, HTTP (80) et HTTPS (443) |
| DNS | **Cloudflare** (DNS uniquement) : `rgf21.com`, `www.rgf21.com`, `bot.rgf21.com` → le VPS |
| Reverse proxy | **nginx** : terminaison HTTPS, HSTS, gzip, fichiers statiques, limitation du débit des requêtes, redirection `www` → domaine principal |
| Certificats | **Let's Encrypt** avec **certbot**, renouvellement automatique (timer systemd) |
| Service | Unité **systemd** : redémarrage automatique, utilisateur dédié, options d'isolation (système en lecture seule, pas de nouveaux privilèges, /tmp privé) |
| Secrets | `.env` et clés privées uniquement sur le serveur, permissions 600, jamais dans git |

## 3. Comment tout est relié

![Architecture](architecture.png)

**Un achat, étape par étape**

1. Sur rgf21.com, le visiteur clique sur *Buy Premium* → le site l'envoie sur Discord pour se connecter.
2. Discord le renvoie avec un **code** à usage unique ; mon serveur l'échange (avec son secret) contre un jeton, lit
   l'identifiant de l'utilisateur, l'ajoute au serveur Discord, puis **révoque le jeton** (je ne le garde pas) et ouvre
   une session signée.
3. Sur la page compte, il choisit une formule, coche la case de **renonciation au droit de rétractation** (droit
   européen) et clique sur Acheter. Mon serveur vérifie le jeton anti-CSRF, n'accepte que les identifiants de prix qu'il
   connaît, et crée une session **Stripe Checkout** qui contient l'identifiant Discord.
4. Il paie sur la page de Stripe.
5. Stripe envoie un **webhook signé** à `bot.rgf21.com/stripe/webhook`. Mon serveur vérifie la signature et, dans **une
   seule transaction** de base de données, enregistre l'identifiant de l'événement (un doublon est donc ignoré), ajoute
   les jours, journalise le paiement et prépare un message pour `#sales`.
6. Après la transaction, le bot donne le **rôle Premium** et envoie un message privé. Si Discord est en panne, le sweep
   horaire donnera le rôle plus tard : aucun paiement n'est jamais perdu.
7. Dans l'application, l'utilisateur clique sur *Re-check* : l'application appelle `/api/premium/verify`, reçoit un
   **jeton signé**, télécharge le **pack Premium chiffré**, et les pages Premium se débloquent.

**Le verrou matériel (HWID)**

- L'application calcule une **empreinte du PC** : un hachage SHA-256 du MachineGuid de Windows, du numéro de série de
  la carte mère et de celui du disque système (plus un sel fixe). Seul le hachage est envoyé.
- Le serveur demande à Discord à qui appartient le jeton (personne ne peut se faire passer pour quelqu'un d'autre),
  vérifie le Premium **dans sa propre base de données**, et lie le compte au premier PC. Un autre PC est refusé jusqu'à
  ce que l'utilisateur fasse `/resetpc` (une fois tous les 30 jours).
- Le serveur répond avec un jeton signé par sa **clé privée RSA**. L'application ne contient que la **clé publique** :
  elle peut vérifier le jeton mais pas en fabriquer un.
- Le contenu payant n'est jamais livré avec l'application. Il est envoyé **à chaque demande**, chiffré pour une clé à
  usage unique générée par l'application, lié à ce PC, **marqué (watermark)** avec l'identifiant Discord de l'acheteur,
  et chaque téléchargement est journalisé.

## 4. Mes choix et pourquoi

| Besoin | Mon choix | Pourquoi (et ce que j'ai écarté) |
|---|---|---|
| Application sans installation | PowerShell + WPF dans un seul `.cmd` | Présent sur tous les PC Windows, mêmes API que les réglages eux-mêmes. Electron pèserait ~100 Mo. |
| Mise à jour automatique | Petit lanceur C# + versions signées | .NET 4.8 est préinstallé ; la vérification de signature empêche les mises à jour malveillantes. |
| Langage serveur | Node.js (JavaScript) | Un seul langage pour le site, l'API, le webhook et le bot ; les bibliothèques officielles Stripe et Discord sont excellentes. |
| Framework web | Express 5, HTML généré côté serveur | Pages simples et rapides ; une CSP stricte est possible car il n'y a pas de script inline. |
| Base de données | SQLite (better-sqlite3) | Un processus sur un serveur : pas de serveur de BDD à administrer, et les **transactions synchrones** rendent l'idempotence du webhook simple et fiable. |
| Identité | OAuth2 Discord | Mes utilisateurs sont déjà sur Discord ; aucun mot de passe à stocker ; le rôle Premium est visible par le staff. |
| Paiement | Stripe Checkout + webhooks | Aucune donnée de carte sur mon serveur (PCI), 3-D Secure géré, abonnements, remboursements et portail client inclus. |
| Source de vérité du paiement | Le **webhook**, pas la page de succès | Une redirection peut être falsifiée ou perdue ; un webhook signé est authentique et Stripe le renvoie en cas d'échec. |
| Protection du contenu payant | Packs chiffrés côté serveur | L'obfuscation se contourne toujours ; un contenu qui n'est jamais livré ne peut pas être extrait du téléchargement. |
| Hébergement | VPS + systemd + nginx | Peu coûteux, et je maîtrise et j'apprends toute la chaîne (DNS, TLS, pare-feu, service). Un Dockerfile existe pour la suite. |
| DNS | Cloudflare, DNS uniquement | DNS fiable et simple ; le TLS reste sur mon nginx (certbot valide directement). |
| Deux noms d'hôte | `rgf21.com` (site) et `bot.rgf21.com` (API + webhook) | Sépare le site public de l'API machine-à-machine (règles nginx différentes : limitation sur le site, corps brut pour le webhook). |
| Tests | `node:test` intégré, dépendances simulées | 141 tests qui tournent hors ligne en ~2 s ; de faux Stripe/Discord/horloge rendent les paiements et l'expiration testables. |

## 5. Compétences du BTS mobilisées

| Domaine | Dans ce projet |
|---|---|
| **Administration système (Linux)** | Serveur Ubuntu installé et administré ; utilisateurs et droits (utilisateur dédié `calibot`, permissions 600 sur les secrets) ; unité **systemd** avec isolation ; journaux avec `journalctl` ; timers (certbot) ; gestion des paquets ; environnement Node |
| **Réseau** | Enregistrements **DNS** (A pour le domaine, www et le sous-domaine) chez Cloudflare ; ports et **pare-feu** (ufw) ; **reverse proxy** (nginx → 127.0.0.1:3000) ; redirection HTTP→HTTPS ; comportement IPv4/IPv6 (`gai.conf`, ordre DNS de Node) ; redirection OAuth en boucle locale côté client |
| **Sécurité** | TLS (Let's Encrypt), HSTS, SSH par clé + fail2ban ; gestion des secrets ; **signatures RSA**, **chiffrement hybride** (RSA-OAEP + AES-256 + HMAC), hachage (SHA-256) ; OAuth2 ; CSRF, CSP, cookies signés ; limitation de débit ; moindre privilège ; vérification de signature des webhooks ; modèle de menaces et limites |
| **Cloud et API** | Intégration d'API SaaS (**Stripe**, **Discord** REST + Gateway + OAuth2, X) ; conception de ma propre **API REST** ; webhooks et **idempotence** ; fournisseur DNS ; fournisseur VPS ; patron « outbox » pour des effets de bord fiables |
| **Développement** | JavaScript (modules ES), PowerShell, C# ; schéma SQL et migrations ; tests automatisés (141) ; organisation du code en modules |
| **Exploitation** | Procédure de déploiement (installer → vérifier → tester → redémarrer → contrôler), chaîne de publication (signature + mise en ligne), point de santé `/health`, notification du staff à chaque déploiement, diagnostic par les journaux, script de sauvegarde |
| **Projet / entreprise** | Vrai produit avec des utilisateurs et des paiements ; tarification ; renonciation au droit de rétractation (droit UE) ; CGU, politique de confidentialité et de remboursement ; support communautaire (tickets) |

## 6. Problèmes résolus

### 6.1 Boutons Discord en échec : un problème IPv6/DNS en production

**Symptôme.** Parfois, un clic sur un bouton du bot ou une commande affichait *« Cette interaction a échoué »*. Les
journaux montraient `DiscordAPIError[10062]: Unknown interaction`.

**Analyse.** Discord laisse **3 secondes** à un bot pour accuser réception d'une interaction. Le temps était perdu dans
le **réseau** : la connexion sortante du VPS vers Discord mettait parfois trop longtemps à s'établir. L'API de Discord
répond en IPv6 et en IPv4, et par défaut le serveur essayait **d'abord l'IPv6** ; sur cette route, les nouvelles
connexions étaient parfois lentes, donc la réponse arrivait après les 3 secondes.

**Correction (à plusieurs niveaux).**
- Au niveau du système : `/etc/gai.conf` → `precedence ::ffff:0:0/96 100` (préférer l'IPv4 lors de la résolution).
- Dans Node : `NODE_OPTIONS=--dns-result-order=ipv4first` dans l'unité systemd.
- Garder la connexion vers Discord **chaude** : un petit `GET /gateway` toutes les 40 s et un pool de connexions avec
  un keep-alive plus long, pour qu'un clic ne paie jamais DNS + TCP + TLS.
- **Mesurer** : chaque interaction journalise maintenant le temps de son accusé de réception (`[ack] … total=…ms`) et un
  keep-alive lent est signalé.

**Résultat.** Les journaux de production montrent quatre erreurs `Unknown interaction` le 17 novembre 2026, toutes avant
la modification de `gai.conf` cet après-midi-là, et aucune depuis.

**Leçon.** Un « bug » peut venir du réseau et non du code. Les journaux et les mesures de temps l'ont révélé ; la
correction est documentée dans le dépôt (`deploy/gai.conf.snippet`, `deploy/cali-premium-bot.service`).

### 6.2 Déploiement « périmé » : la correction était sur le serveur mais ne tournait pas

**Symptôme.** Après avoir copié le nouveau code, le comportement ne changeait pas (ou un nouveau style du site
n'apparaissait pas).

**Cause.** Node charge le code une seule fois au démarrage : les nouveaux fichiers ne font rien tant que le **service
n'est pas redémarré**. Pour le site, les navigateurs gardaient aussi l'ancien CSS/JS en cache.

**Correction.**
- Une procédure de déploiement fixe : `npm ci` → `npm run check` → `npm test` → `systemctl restart` → lecture des
  journaux → `curl /health`.
- À chaque démarrage, le bot publie dans `#staff-updates` **quels fichiers du serveur ont changé depuis le dernier
  démarrage** (il garde un instantané des fichiers dans la base), donc un déploiement non redémarré se voit tout de suite.
- Les URL des fichiers statiques portent une version (`?v=…`), augmentée à chaque changement de style, pour que les
  navigateurs téléchargent les nouveaux fichiers.

### 6.3 Webhooks Stripe : fiabilité et exactitude

- **Corps brut** : Stripe signe les octets exacts. Si un analyseur JSON passait avant, il les modifierait et toutes les
  signatures échoueraient. La route du webhook est déclarée **avant** tout analyseur et lit le corps brut ; nginx ne le
  modifie pas.
- **Doublons** : Stripe peut envoyer le même événement plusieurs fois. L'identifiant est enregistré **dans la même
  transaction** que le changement, donc le temps n'est jamais ajouté deux fois.
- **Quel événement ajoute du temps** : pour un abonnement, `checkout.session.completed` lie seulement le client ; c'est
  la **facture payée** qui ajoute les jours (première période et chaque renouvellement). Les factures de prorata
  n'ajoutent rien.
- **Versions de l'API** : les versions récentes de l'API Stripe ont déplacé les infos d'abonnement sur les factures
  (`parent.subscription_details`) ; le code lit l'ancienne et la nouvelle forme.
- **Remboursements** : chaque paiement mémorise combien de jours il a ajouté, donc un remboursement retire exactement
  cette durée (31, 92 ou 366).
- **Discord en panne pendant un paiement** : les changements de rôle se font après la validation ; les échecs sont
  réparés par le sweep horaire. Les messages `#sales` passent par une table **outbox** : ils sont réessayés et jamais
  publiés deux fois.

### 6.4 Le verrou matériel

- **Vie privée** : il fallait un identifiant de PC stable sans collecter de données matérielles personnelles → hachage
  de trois identifiants avec un sel ; le serveur ne voit que le hachage.
- **Condition de concurrence** : deux PC qui vérifient au même moment pourraient tous les deux « se lier ». La liaison
  est une **mise à jour conditionnelle** (« seulement s'il n'y a pas encore de PC ») ; le perdant reçoit `hwid_mismatch`.
- **Anciens jetons après un changement de PC** : un jeton émis avant `/resetpc` doit cesser de fonctionner → le point
  d'accès du pack refuse les jetons émis avant la dernière liaison.
- **Utilisateurs hors ligne** : des jetons signés avec une date d'expiration permettent à l'application de fonctionner
  24 h sans le serveur, sans faire confiance au client.
- **Piratage** : au lieu de cacher du code dans l'application (toujours contournable), le contenu Premium reste sur le
  serveur et est envoyé chiffré à chaque demande ; une application modifiée n'obtient donc rien.

### 6.5 PowerShell 5.1 n'a pas AES-GCM

Windows PowerShell 5.1 tourne sur .NET Framework, qui n'a pas AES-GCM. J'ai donc utilisé une construction standard
**chiffrer-puis-authentifier** : AES-256-CBC + HMAC-SHA256, clés protégées par RSA-OAEP, MAC lié à un nonce et à
l'empreinte du PC. Les tests vérifient qu'un octet modifié, un mauvais PC ou une mauvaise clé sont refusés.

## 7. Ce que j'ai appris

- Construire une **chaîne complète**, du nom de domaine jusqu'au client qui paie : DNS → pare-feu → nginx → TLS →
  application → base de données → API tierces.
- **Ne jamais faire confiance au client** : l'identité est vérifiée auprès de Discord, le droit Premium vient uniquement
  de ma base, les paiements uniquement des webhooks signés.
- L'**idempotence et les transactions** sont ce qui rend les paiements fiables.
- La **cryptographie appliquée** : quand signer (jetons, mises à jour) et quand chiffrer (packs), clé publique et clé
  privée, à quoi sert un MAC.
- L'**exploitation** : d'abord les journaux et les mesures, une procédure de déploiement reproductible, rendre les
  pannes visibles (notifications au staff), le moindre privilège pour les services.
- Les **tests automatisés** me permettent de modifier le code des paiements en toute confiance.
- Les contraintes du monde réel : droit de la consommation européen (rétractation), pages légales, support utilisateur.

## 8. Limites et suite du projet

| Aujourd'hui | Prochaine étape |
|---|---|
| Déploiement manuel sur le VPS | **GitHub Actions** : `check` + `test` + scan des secrets à chaque push, déploiement par SSH avec vérification de santé |
| systemd directement | Image **Docker** (le Dockerfile est déjà dans le dépôt) + compose avec nginx |
| Pas de supervision externe | Surveillance de `/health`, alertes sur les erreurs/redémarrages et les webhooks en échec |
| Le script de sauvegarde existe mais n'est pas planifié | Le planifier (cron/timer systemd) et envoyer des copies chiffrées sur **Cloudflare R2** ; tester une restauration |
| `RGF21.exe` non signé (code signing) | Certificat **Authenticode** pour supprimer l'avertissement SmartScreen |
| Limitation de débit en mémoire, un seul processus | Stockage partagé (ex. Redis) si le service tourne un jour sur plusieurs instances |

## 9. Pitch oral de 2 minutes

> Bonjour. Mon projet s'appelle **RGF21** : c'est une application d'optimisation Windows pour les joueurs que je vends
> en ligne, et surtout l'**infrastructure cloud** que j'ai construite pour la faire fonctionner.
>
> L'application applique des réglages de jeu en un clic et peut annuler chaque changement. Il y a une version gratuite
> et un abonnement Premium à dix dollars par mois.
>
> Pour la vendre, j'ai déployé mon propre **serveur Ubuntu** chez Contabo. **Cloudflare** gère le DNS de rgf21.com, un
> pare-feu **ufw** n'ouvre que SSH, HTTP et HTTPS, et **nginx** sert de reverse proxy avec des certificats **Let's
> Encrypt**. Derrière, un seul service **Node.js** géré par **systemd** fait tourner le site, l'API et un bot Discord,
> avec une base **SQLite**.
>
> Le client se connecte avec **OAuth2 Discord**, paie sur **Stripe Checkout**, et Stripe prévient mon serveur avec un
> **webhook signé**. Dans une seule transaction, j'ajoute les jours Premium et j'enregistre l'événement : un paiement ne
> peut jamais être compté deux fois. Ensuite, le bot donne automatiquement le rôle Premium.
>
> Côté sécurité, le Premium est **lié à un seul PC** grâce à une empreinte matérielle hachée, le serveur renvoie des
> **jetons signés en RSA**, et le contenu payant n'est jamais livré dans l'application : il est envoyé **chiffré à chaque
> demande** et marqué avec l'identifiant de l'acheteur. Les mises à jour sont elles aussi signées, personne ne peut
> diffuser une fausse version.
>
> En production, j'ai résolu de vrais problèmes, par exemple des interactions Discord qui échouaient à cause d'une
> **route IPv6**, que j'ai trouvée grâce aux journaux et corrigée au niveau du système et de l'application.
>
> Le projet compte **141 tests automatisés**. Les prochaines étapes sont le CI/CD avec GitHub Actions, Docker, la
> supervision et des sauvegardes hors site. Merci, je suis prêt pour vos questions.

## 10. Questions probables du jury et réponses

**1. Pourquoi un VPS et pas une plateforme cloud comme AWS, Azure ou Railway ?**
Le coût et l'apprentissage. Un VPS coûte quelques euros par mois et m'oblige à tout gérer moi-même : système, pare-feu,
DNS, TLS, reverse proxy, gestion du service. C'est exactement le périmètre du BTS. Le code reste portable : il y a un
Dockerfile, donc passer plus tard sur une plateforme de conteneurs est simple.

**2. Pourquoi SQLite plutôt que MySQL ou PostgreSQL ?**
Un processus sur un serveur, un trafic modeste. SQLite ne demande pas de serveur de base de données, c'est un seul
fichier à sauvegarder, et ses transactions synchrones simplifient la logique du webhook : « enregistrer l'événement +
ajouter le temps » se fait de façon atomique. Si un jour il fallait plusieurs serveurs, je passerais à PostgreSQL.

**3. Comment être sûr qu'un paiement n'est pas compté deux fois ?**
Chaque événement Stripe a un identifiant unique. Je l'insère dans `processed_events` (clé primaire) **dans la même
transaction** que le changement. Si Stripe renvoie l'événement, l'insertion échoue, rien ne change et je réponds 200.

**4. Comment savoir qu'un webhook vient vraiment de Stripe ?**
Stripe signe chaque requête avec un secret partagé (en-tête `Stripe-Signature` avec un horodatage). Je la vérifie sur le
corps brut avec la bibliothèque officielle ; une signature invalide ou trop ancienne reçoit une erreur 400 et rien ne se passe.

**5. Que se passe-t-il si le serveur est en panne au moment d'un paiement ?**
Stripe réessaie d'envoyer le webhook pendant jusqu'à 3 jours. Quand le serveur revient, l'événement est traité. Et si
seul Discord est en panne, le temps est quand même enregistré et le sweep horaire donne le rôle plus tard.

**6. Où sont stockés les secrets ? Et si l'un d'eux fuit ?**
Uniquement sur le serveur, dans `.env` et `data/*.pem`, avec des permissions 600, appartenant à l'utilisateur du
service, jamais dans git (ce dépôt a été analysé avec gitleaks). Chaque secret peut être renouvelé : jeton Discord, clés
Stripe, secret du webhook. La clé de signature des mises à jour est séparée car c'est la plus sensible.

**7. On ne peut pas simplement pirater l'application puisque c'est un script PowerShell ?**
On peut modifier le script, oui. C'est pour ça que la protection n'est pas dans l'application : le contenu Premium est
sur le serveur et n'est envoyé, chiffré, qu'après vérification du paiement, du PC et d'un jeton signé. Une application
piratée n'a rien à débloquer.

**8. Expliquez le verrou matériel. Est-ce respectueux de la vie privée ?**
L'application hache trois identifiants matériels avec SHA-256 et un sel ; le serveur ne stocke que le hachage, qu'on ne
peut pas retransformer en numéros de série. C'est expliqué dans les conditions et la politique de confidentialité.
L'utilisateur peut changer de PC avec `/resetpc` une fois tous les 30 jours.

**9. Quelle est la différence entre signer et chiffrer dans votre projet ?**
Signer prouve **qui** a produit quelque chose et que rien n'a été modifié (jetons de licence, mises à jour) : la clé
privée signe, la clé publique dans l'application vérifie. Chiffrer cache le **contenu** (pack Premium) : seule
l'application qui détient la clé privée à usage unique peut le lire.

**10. Pourquoi utiliser à la fois RSA et AES ?**
RSA est lent et ne chiffre qu'une petite quantité de données, donc je l'utilise pour protéger une clé AES aléatoire
(chiffrement hybride). AES-256 chiffre le pack, et HMAC-SHA256 détecte toute modification.

**11. Comment fonctionne le HTTPS sur votre serveur ?**
Let's Encrypt fournit un certificat gratuit une fois que certbot a prouvé que je contrôle le domaine. nginx l'utilise
pour terminer le TLS ; HSTS impose le HTTPS aux navigateurs ; certbot renouvelle automatiquement grâce à un timer
systemd. Node lui-même n'écoute que sur 127.0.0.1.

**12. Quel est le rôle de Cloudflare ?**
C'est mon fournisseur DNS : des enregistrements A pour `rgf21.com`, `www` et `bot` pointent vers le VPS. J'ai laissé le
proxy désactivé (« DNS only »), donc le TLS est géré par mon nginx et la validation Let's Encrypt arrive directement sur
mon serveur.

**13. Comment déployez-vous une nouvelle version ?**
Serveur : copier le code, `npm ci`, `npm run check`, `npm test`, `systemctl restart`, vérifier `journalctl` et `/health`.
Le bot publie ensuite la liste des fichiers modifiés. Application : `publish-release.js` signe la nouvelle version et
écrit `version.json` ; chaque lanceur l'installe à son prochain démarrage après avoir vérifié la signature.

**14. Comment sécurisez-vous le serveur lui-même ?**
SSH uniquement par clé avec fail2ban, mises à jour de sécurité automatiques, ufw qui n'autorise que 22/80/443, Node
limité à localhost, un utilisateur dédié non root, et l'isolation systemd (`ProtectSystem=strict`, `NoNewPrivileges`,
`PrivateTmp`, écriture autorisée seulement dans le dossier des données).

**15. Quel a été le problème le plus difficile ?**
Les erreurs Discord « interaction échouée ». Le code était correct ; le retard venait du réseau, car les connexions
sortantes essayaient d'abord l'IPv6. Je l'ai trouvé grâce aux journaux et aux mesures de temps, et corrigé au niveau du
système (`gai.conf`) et dans Node (`--dns-result-order=ipv4first`), plus une connexion maintenue active.

**16. Comment tester du code qui dépend de Stripe et Discord ?**
Par injection de dépendances : les fonctions reçoivent le client Stripe, `fetch` et l'horloge en paramètres. Dans les
tests, je passe de fausses versions et une base SQLite en mémoire, donc 141 tests tournent hors ligne en environ
2 secondes, y compris les paiements, remboursements et expirations.

**17. Que feriez-vous en premier pour améliorer le projet ?**
Des sauvegardes automatiques hors site (vers Cloudflare R2), puis le CI/CD avec GitHub Actions et une supervision
externe avec alertes.

**18. Pourquoi utiliser Discord pour la connexion ?**
Ma communauté et le support sont sur Discord, le rôle Premium y est donné, et je n'ai jamais à stocker de mots de passe.
OAuth2 me donne un identifiant vérifié ; je révoque le jeton Discord juste après la connexion.

## 11. Glossaire

| Terme | Signification |
|---|---|
| VPS | Serveur privé virtuel : une machine virtuelle louée à un hébergeur (Contabo) |
| Reverse proxy | Serveur (nginx) qui reçoit les requêtes publiques et les transmet à une application interne |
| TLS / HTTPS | Chiffrement du trafic web ; certificat fourni par Let's Encrypt |
| HSTS | En-tête qui oblige les navigateurs à toujours utiliser HTTPS pour ce site |
| systemd | Gestionnaire de services Linux : démarre, redémarre et isole l'application |
| Enregistrement DNS A | Associe un nom (rgf21.com) à une adresse IPv4 |
| OAuth2 | Standard pour se connecter avec un autre compte (Discord) sans partager de mot de passe |
| Webhook | Appel HTTP qu'un service (Stripe) fait vers mon serveur quand un événement se produit |
| Idempotence | Traiter deux fois la même requête a le même effet qu'une seule fois |
| HWID | Identifiant matériel : ici un hachage qui identifie un PC |
| RSA | Cryptographie à clé publique, utilisée ici pour les signatures et la protection des clés |
| AES / HMAC | Chiffrement symétrique / code d'authentification de message |
| CSRF / CSP | Protection contre la falsification de requêtes / politique de sécurité du contenu contre les scripts injectés |
