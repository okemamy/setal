<p align="center">
  <img src="docs/icon.png" width="128" alt="Icône de Setal">
</p>

<h1 align="center">Setal</h1>

<p align="center">
  <b>Réduire les « Données système » de ton Mac, sans risque.</b><br>
  Petite app macOS open source pour développeurs.<br>
  14 langues : English · Français · Español · Português · Deutsch · Italiano · Nederlands · Русский · Türkçe · العربية · 日本語 · 한국어 · 简体中文 · 繁體中文
</p>

<p align="center">
  <img src="docs/screenshot.png" width="760" alt="Fenêtre de Setal">
</p>

> *Setal* — « nettoyer, rendre propre » en wolof. Clin d'œil au mouvement
> **Set Setal** qui a vu la jeunesse de Dakar nettoyer la ville en 1990.
> Une app [OKEMAMY](http://okemamy.com/) · [Read in English](README.md).

## Pourquoi

Sur un Mac de développeur, **Réglages › Stockage › Données système** dépasse
vite 200 Go. Ce n'est pas le système : c'est le disque virtuel de Docker, les
simulateurs iOS, les caches Gradle, les émulateurs Android, de vieux runtimes
Xcode, des `node_modules`…

Setal vient d'un vrai nettoyage : 203 Go de Données système, 34 Go libres.
Docker (47 Go), simulateurs iOS (25 Go), Gradle (18 Go) et émulateurs Android
(21 Go) en tête. Après : **139 Go libres**.

## Ce qu'elle nettoie

- **Onglet Données système** : Docker (Docker Desktop, OrbStack, Colima),
  Xcode et simulateurs (DerivedData, DeviceSupport, aperçus, runtimes
  obsolètes…), Android et Flutter, gestionnaires de paquets (npm, Yarn, pnpm,
  bun, Homebrew, uv, Cargo, Go, Maven, `~/.cache`), anciennes versions d'IDE,
  caches des apps Electron et Chrome, mises à jour iOS, sauvegardes iPhone,
  installeurs dans Téléchargements, caches, journaux, instantanés Time
  Machine, Corbeille, bases PostgreSQL de test (`app_test`, `app_test-3`…).
- **Onglet Projets** : `node_modules`, `build`, `.dart_tool`, `Pods`,
  `.gradle`, `target`, `.build`, `.next`… dans ton dossier de code. Les
  projets inactifs depuis 30 jours (réglable) sont présélectionnés.
- **Onglet Worktrees** : les worktrees git de tes dépôts (y compris ceux des
  agents dans `.claude/worktrees`). Ceux dont la branche est fusionnée dans
  `main`, `master` ou `develop`, sans modification et intouchés depuis 24 h
  sont présélectionnés, et retirés avec `git worktree remove`.
- **Onglet Mémoire** : mémoire utilisée, swap et pression en direct, puis les
  processus de dev qui tournent pour rien : serveurs de langage ouverts
  depuis des jours, démons Gradle et Kotlin, serveurs `bin/dev`, bases
  Homebrew, machine virtuelle de Docker Desktop, émulateurs Android. Les apps
  les plus gourmandes sont montrées pour information : Setal ne les quitte
  jamais.

## Sécurité

- **Analyse d'abord**, rien n'est supprimé avant « Nettoyer ».
- **Trois niveaux de risque** : Sûr · À reconstruire · Perte de données
  (jamais coché par défaut, toujours confirmé).
- **Garde-fou** : suppression uniquement dans `~/Library/…` ou un dossier
  caché du home, jamais un dossier de premier niveau.
- **Tes fichiers vont à la Corbeille** : sauvegardes iPhone et installeurs
  sont mis à la Corbeille, pas supprimés.
- **Un artefact de projet doit être prouvé** : un dossier `build` n'est
  retenu que si le fichier de son écosystème est à côté, revérifié juste
  avant la suppression.
- **Git et PostgreSQL suppriment eux-mêmes** : `git worktree remove` sans
  `--force` (refus s'il reste des changements), `git branch -d` (refus d'une
  branche non fusionnée, jamais `main`, `master` ni `develop`). Seules les
  bases dont le nom contient le mot `test` sont supprimées, jamais une base
  ouverte.
- **Processus arrêtés en douceur** : `SIGTERM` après avoir vérifié que le PID
  désigne toujours la même commande, `brew services stop` pour les bases
  Homebrew.
- **Journal** de chaque commande et chemin.

Les règles sont dans [`PathGuard.swift`](Sources/SetalCore/PathGuard.swift),
[`ProjectScanner.swift`](Sources/SetalCore/ProjectScanner.swift),
[`Worktrees.swift`](Sources/SetalCore/Worktrees.swift),
[`Postgres.swift`](Sources/SetalCore/Postgres.swift) et
[`Memory.swift`](Sources/SetalCore/Memory.swift), couvertes par des tests.

## Soutenir Setal

Setal est gratuite et open source. Si elle t'a fait gagner des gigaoctets,
tu peux soutenir son développement :

<p align="center">
  <a href="https://paypal.me/sybirante"><img src="https://img.shields.io/badge/Faire%20un%20don-PayPal-00457C?logo=paypal&logoColor=white" alt="Faire un don avec PayPal"></a>
</p>

Une étoile sur GitHub, un bug signalé ou un nouveau cas de nettoyage
proposé aident tout autant.

## Installer

Télécharger le `.zip` dans les [Releases](../../releases), ou :

```bash
./build-app.sh --install
```

Les versions publiées sont signées (Developer ID) et notarisées par Apple :
elles s'ouvrent sans alerte. App universelle Apple Silicon et Intel, macOS 14
ou plus récent.

### Édition Mac App Store

Setal est aussi sur le Mac App Store. Les apps y tournent dans le bac à sable
d'Apple, donc cette édition en fait moins :

- elle demande une fois l'accès à ton dossier personnel ;
- Données système : seulement les éléments qui suppriment des fichiers
  (Xcode, Gradle, Android, Yarn, bun, Cargo, Maven, IDE, caches, journaux,
  sauvegardes, installeurs, Corbeille). Pas de Docker, simulateurs
  (`simctl`), Homebrew, npm, pnpm, uv, Go, Time Machine ni PostgreSQL : le
  bac à sable interdit de lancer ces outils ;
- Projets et Worktrees : identiques (avec le `git` d'Xcode) ;
- Mémoire : liste les processus et copie la commande pour les arrêter, sans
  les arrêter elle-même.

Même code, mêmes règles de sécurité : l'app détecte le bac à sable au
lancement. [Politique de confidentialité](PRIVACY.md).

## Prérequis

Chaque onglet n'utilise que les outils déjà installés ; s'il en manque un,
ses éléments sont simplement indisponibles.

| Fonction | Il faut |
|---|---|
| Docker | Docker Desktop, OrbStack ou Colima, démarré |
| Simulateurs et runtimes | Xcode (`xcrun simctl`) |
| Onglet Worktrees | `git` (Command Line Tools d'Xcode) |
| Bases PostgreSQL de test | `psql` qui se connecte au serveur local sans mot de passe (Homebrew, Postgres.app) |
| Onglet Mémoire | rien |

## Autorisations

Certains éléments (sauvegardes iPhone, Corbeille) sont dans des dossiers
protégés par macOS. Setal affiche **Autoriser…** à côté : le bouton ouvre
**Réglages Système › Confidentialité et sécurité › Accès complet au disque**,
où l'on active Setal. Tout le reste marche sans.

Quand Docker est arrêté, macOS peut demander si Setal peut accéder aux
données d'autres apps : c'est Setal qui mesure l'image disque de Docker. On
peut refuser.

## Langues

14 langues : français, anglais, espagnol, portugais, allemand, italien,
néerlandais, russe, turc, arabe, japonais, coréen, chinois simplifié et
traditionnel. L'app suit la langue du système ; on peut la changer dans
**Setal › Réglages… (⌘,)**. Textes dans `Resources/Localizable.xcstrings` ; après avoir
ajouté un texte : `./Scripts/sync-strings.sh`, puis traduire dans Xcode.

## Développement

```bash
swift test                    # tests : garde-fou, scanners, worktrees, processus…
swift run Setal               # lancer sans empaqueter
./build-app.sh --install      # build/Setal.app, copiée dans ~/Applications
SIGN_IDENTITY="Developer ID Application: …" ./build-app.sh
NOTARY_PROFILE=setal ./Scripts/notarize.sh   # notariser + agrafer → dist/
# ou avec une clé API App Store Connect : ASC_KEY_PATH, ASC_KEY_ID, ASC_ISSUER_ID
```

Publier une version : changer la version dans `Resources/Info.plist`,
déplacer les notes « Unreleased » du [CHANGELOG](CHANGELOG.md), puis
`git tag v1.2.0 && git push origin main v1.2.0`. Le workflow
[Release](.github/workflows/release.yml) teste, signe, notarise et publie le
zip dans les Releases GitHub. Pour le Mac App Store : `./build-app.sh --store` avec
`STORE_IDENTITY`, `STORE_PROFILE` et `STORE_INSTALLER`, puis
`./Scripts/upload-app-store.sh` avec la clé API App Store Connect (voir le
README anglais).

## Pas couvert (exprès)

- Les caches système de `/Library` ou `/private/var` (droits admin).
- Les anciennes versions d'Xcode dans `/Applications` : à supprimer dans le Finder.
- Les pièces jointes de Mail et Messages : données personnelles.

## Contribuer

Voir [CONTRIBUTING.md](CONTRIBUTING.md). Licence [MIT](LICENSE) © 2026 [OKEMAMY](http://okemamy.com/).
