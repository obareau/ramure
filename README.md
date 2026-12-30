<div align="center">

<img src="docs/icone.png" width="112" alt="">

# Ramure

**Des cartes mentales qui donnent envie d'écrire.**

Les versions Ubuntu et Windows, sans compte, sans abonnement, sans réseau.<br>
Tes cartes sont des fichiers à toi, et elle ouvre ceux de Freeplane.

**Télécharger :** [Ubuntu](https://github.com/obareau/ramure/releases/tag/v1.12.1-ubuntu) · [Windows](https://github.com/obareau/ramure/releases/tag/v1.12.1-windows) · [Nouveautés](https://github.com/obareau/ramure/releases)

**Guide complet :** [Ubuntu](docs/GUIDE-ubuntu.md) · [Windows](docs/GUIDE-windows.md)

Ubuntu · Windows 64 bits · Python et Qt 6 · code sous licence MIT

Pour le Mac, c'est la [branche main](https://github.com/obareau/ramure/tree/main).

</div>

![Une carte se construit au clavier : idées, accolade, flèche, style, papier noir](docs/demo.gif)

## Pourquoi une de plus

Freeplane sait tout faire, mais il n'est pas beau. Ramure part de l'inverse : l'idée centrale est un boîtier, les branches sont des câbles, et le chemin jusqu'à l'idée choisie s'allume. Chaque branche porte une trame tirée de son titre : on la reconnaît avant de l'avoir lue.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/ramure-nuit.png">
  <img src="docs/ramure-jour.png" alt="Une carte avec jauge, tampons, accolade et flèche">
</picture>

## Écrire sans lâcher le clavier

**Tab** ajoute une idée dessous, **Retour** une idée à côté. Tout le reste attend que tu en aies besoin.

- **Réunir** : une accolade rassemble des idées voisines sous une conclusion.
- **Relier** : une flèche va d'une idée à une autre, où qu'elles soient.
- **Poser** : une idée se range toute seule, ou reste exactement où tu la lâches.
- **Marquer** : important, fait, tampons, jauges, images, sons, notes et liens.
- **Retrouver** : chercher, filtrer, isoler une branche, replier le reste.

## Partir d'un modèle

![Les modèles poussent sous la souris ; un clic, et la carte est prête à remplir](docs/modeles.gif)

**Ctrl+Maj+N** ouvre l'étagère : projet, réunion, décision, histoire, émission, partie de jeu. Passe dessus, la carte pousse ; clique, elle est à toi. Une carte qui te sert souvent devient un modèle à son tour.

## Attraper une idée au vol

![On note une idée par-dessus une autre app, elle attend dans la carte](docs/eclair.gif)

Un raccourci à toi, depuis n'importe quelle app. Tu écris, Retour, c'est rangé dans la branche « À ranger » de ta carte. Tu n'as pas quitté ce que tu faisais. Le raccourci se choisit dans le menu Fichier et marche même si Ramure est fermée.

## Habiller d'un seul geste

![En quelques clics, tout un niveau change de forme et de couleur](docs/niveau.gif)

Couleurs, formes et lettres se règlent pour une idée, ou pour **tout un niveau** d'un coup. Les idées à venir suivent.

## Raconter sa carte

![Ctrl+Maj+P passe en plein écran, la vue glisse d'une idée à l'autre, puis Échap revient à la carte](docs/recit.gif)

**Ctrl+Maj+P**, et ta carte devient une présentation, sans diapos à fabriquer. Chaque appui sur **→** glisse vers l'idée suivante, en grand et en plein écran. À la fin, la vue recule et montre tout.

## Montrer sa carte

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/pousse-nuit.gif">
  <img src="docs/pousse-jour.gif" alt="La carte se construit toute seule, idée après idée">
</picture>

Ramure en fait un **GIF animé** où la carte pousse toute seule, idée après idée. Celui-ci en sort tel quel. Il pèse en général moins d'un mégaoctet : à glisser dans un message, un site ou un README.

## Et si ta carte sert à autre chose

Ces outils restent dans les menus tant que tu ne les appelles pas.

### Mener une partie de jeu de rôle

![Une idée dévoilée surgit chez les joueurs ; les points de vie du drone, non](docs/voile.gif)

Voile une branche : elle disparaît chez les joueurs. Écris `*PV` au lieu de `PV`, et les points de vie d'un adversaire restent entre toi et ta carte. Dés, pile ou face, combat au tour par tour et journal sont sous la carte. → [Guide](docs/GUIDE-windows.md#mener-une-partie)

![L'écran du MJ : dés, combat, journal](docs/mj.png)

### Passer à l'antenne

![Le conducteur : l'ordre de passage, le texte à dire, le temps qui reste et le retard](docs/antenne.gif)

Donne une durée aux idées, dépose tes sons, puis **Ctrl+Alt+P**. La carte devient un conducteur : l'ordre de passage à gauche, ton texte en grand, et en haut le temps qui reste, l'avance ou le retard. **F** le met en plein écran. → [Guide](docs/GUIDE-windows.md#passer-à-lantenne)

### Noter un patch de synthé

![Des modules reliés par des câbles de couleur](docs/patch.png)

Une idée devient un module avec ses prises ; on tire les câbles audio, CV, gate et MIDI. Ramure en fait une feuille à recopier. → [Guide](docs/GUIDE-windows.md#patcher)

### Et encore

- **Vérifier avec le canon** : lier les idées à des fiches Markdown, un coffre Obsidian par exemple, et voir ce qui ne concorde plus. → [Guide](docs/GUIDE-windows.md#vérifier-avec-le-canon)

## Installer

### Ubuntu

1. Télécharge `ramure_1.12.1_all.deb` depuis la [page de la version](https://github.com/obareau/ramure/releases/tag/v1.12.1-ubuntu).
2. Dans un terminal, là où il est :

```bash
sudo apt install ./ramure_1.12.1_all.deb
```

Ramure apparaît dans les applications, et un double-clic sur une carte `.ramure` l'ouvre. Pour l'enlever : `sudo apt remove ramure`.

### Windows

1. Télécharge `Ramure-1.12.1-installateur.exe` depuis la [page de la version](https://github.com/obareau/ramure/releases/tag/v1.12.1-windows) et ouvre-le. Il s'installe pour ton compte, sans droits d'administrateur.
2. Le programme n'est pas signé : si Windows affiche un avertissement, clique sur **Informations complémentaires**, puis **Exécuter quand même**.

Ramure apparaît dans le menu Démarrer, et un double-clic sur une carte `.ramure` l'ouvre. Pour l'enlever : Paramètres → Applications. Tes cartes restent.

Sans installation : décompresse `Ramure-1.12.1-windows.zip` et lance `Ramure.exe`.

### Ce qui change par rapport au Mac

- Les fichiers `.ramure` sont les mêmes, dans les deux sens.
- ⌘ devient Ctrl et ⌥ devient Alt.
- Le raccourci de la saisie éclair est à choisir dans le menu Fichier. Sous Ubuntu, il passe par GNOME ; ailleurs, lie une touche à `ramure --eclair`. Sous Windows, un petit guetteur démarre alors avec ta session, et « Retirer » l'enlève.
- Un son rangé par le Mac se retrouve s'il est à côté de la carte. Sinon, Ramure demande où il est.
- Pas d'onglets ni d'historique des versions du système. À la place : enregistrement automatique, brouillon repris après un arrêt brutal, et « Revenir à la version d'ouverture ».

## Les touches à connaître

| Touche | Effet |
|---|---|
| **Tab**, **Retour** | idée dessous, idée à côté |
| **Espace** | replier, déplier |
| **Ctrl+L**, **Ctrl+K** | important, fait |
| **Ctrl+Maj+J**, **Ctrl+J** | réunir sous une accolade, tirer une flèche |
| **Ctrl+T**, **Ctrl+I** | styles, fiche de l'idée |
| **Ctrl+F**, **Ctrl+0** | chercher, voir toute la carte |
| **F1** | le guide |

La carte d'accueil de l'app rappelle l'essentiel, et le guide donne [tous les raccourcis](docs/GUIDE-windows.md#tous-les-raccourcis).

<details>
<summary>Voir la carte d'accueil</summary>

![La carte d'accueil](docs/carte.png)

</details>

## Tes fichiers

- **Ouvre** : Ramure, Freeplane et FreeMind (`.mm`), OPML, Markdown, texte indenté.
- **Exporte** : PDF, PNG, GIF animé, page web, Markdown, texte, `.mm`, OPML.

Une carte `.ramure` est du JSON lisible. Un import crée toujours une nouvelle carte : l'original n'est jamais modifié.

<details>
<summary>Ce qui est repris de Freeplane, et ce qui ne l'est pas</summary>

**Repris :** couleurs, formes, lettres, styles nommés et par niveau, accolades de résumé, nuages, icônes, attributs, détails, flèches, liens internes, images locales.

**Pas repris :** positions libres, formules, scripts et extensions, LaTeX, branches chiffrées, clones, rappels, styles conditionnels. À l'import, Ramure dit ce qu'elle a laissé de côté.

À l'export `.mm`, l'allure est écrite sur chaque idée. Les durées et les sons, que Freeplane n'a pas, deviennent des attributs que Ramure sait relire.

</details>

> [!WARNING]
> Un fichier `.ramure` contient toujours tout : idées voilées, notes, texte des fiches liées. Pour partager une carte sans ses idées voilées, exporte-la, en PDF ou en page web par exemple.

## Construire

Il faut Python 3.12 ou plus récent.

### Ubuntu

```bash
git clone -b ubuntu https://github.com/obareau/ramure.git
cd ramure
linux/bin/ramure        # essayer sans installer
linux/build_deb.sh      # fabriquer le paquet dans linux/build/
```

### Windows

Pour essayer sans installer :

```powershell
git clone -b ubuntu https://github.com/obareau/ramure.git
cd ramure
python -m pip install PyQt6
python linux\bin\ramure
```

Pour fabriquer l'installateur et le zip dans `linux\build` :

```powershell
python -m pip install pyinstaller pillow
winget install JRSoftware.InnoSetup
python linux\windows\fabrique.py
```

Il faut aussi, dans `linux\build\ffmpeg`, les fichiers du dossier `bin` et la licence d'un paquet « win64-lgpl-shared » de [FFmpeg-Builds](https://github.com/BtbN/FFmpeg-Builds/releases). Sans eux, Ramure marche, mais pas les GIF ni les ondes des sons.

### Le code

L'app est dans `linux/`, en Python et PyQt6 : c'est le même code pour Ubuntu et pour Windows. Ce qui les distingue tient surtout dans `system.py` et `veille.py`. Les sources Swift du Mac restent à côté, intactes : elles servent de référence.

<details>
<summary>En ligne de commande</summary>

```bash
ramure --selftest                               # contrôles automatiques
ramure --export carte.mm carte.pdf --nuit       # convertir sans ouvrir de fenêtre
ramure --export carte.ramure carte.gif          # la carte qui pousse
ramure --canon dossier carte.ramure             # lister ce qui diverge des fiches
```

Sous Windows, c'est `ramure-console` au lieu de `ramure`. Il est à côté de `Ramure.exe`, dans `%LOCALAPPDATA%\Programs\Ramure`.

</details>

## Licence

Le code de Ramure est sous licence [MIT](LICENSE). Le programme Windows à télécharger contient aussi PyQt6, sous GPL 3 : les licences sont dans son dossier `Licences`.

Un souci, une envie : les [issues](https://github.com/obareau/ramure/issues) sont ouvertes.
