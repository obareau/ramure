# Ramure

Cartes mentales pour macOS (12.3 et suivants, Apple Silicon et Intel). AppKit pur, sans dépendance.

L'idée centrale est un boîtier, les branches sont des câbles : le chemin du centre à l'idée choisie s'allume en orange. Chaque branche principale porte une trame tirée de son titre.

![Une carte](docs/carte.png)

Chaque idée peut recevoir une couleur de texte, de fond, de câble, un nuage, une forme, des tampons, une image, un détail, des attributs, une note et un lien. Des flèches relient deux idées, où qu'elles soient.

## Installer

Télécharger le zip de la [dernière version](https://github.com/obareau/ramure/releases/latest) et glisser **Ramure.app** dans Applications. L'app n'est pas notarisée par Apple : à la première ouverture, passer par Réglages Système → Confidentialité et sécurité → **Ouvrir quand même**.

## Clavier

| Touche | Effet |
|---|---|
| Tab / Retour / ⇧Retour | idée enfant / sœur après / sœur avant |
| taper, F2 ou ⌘Retour | remplacer, modifier le texte |
| Échap | abandonner la saisie |
| flèches, ⌘ + flèches | se déplacer, déplacer la branche |
| Espace, ⌘1 à ⌘3, ⌥⌘0 | replier, choisir la profondeur, tout déplier |
| ⌘L, ⌘K, ⌘I | voyant, fait, fiche (note, détail, attributs, lien) |
| ⌘T, ⌘B | boîte à styles, gras |
| ⌘J | tirer une flèche vers une autre idée |
| ⌥⌘B | isoler la branche, revenir à toute la carte |
| ⌘[ et ⌘] | idée précédente, suivante |
| ⌘F, ⌥⌘F, ⇧⌘F | chercher, n'afficher que les résultats, remplacer |
| ⌘0 | voir toute la carte |

À la souris : glisser une idée emporte sa branche, double-clic pour écrire, pincer ou ⌘ + molette pour zoomer. ⌘ + clic choisit plusieurs idées, ⇧ + glisser les entoure, ⌥ + glisser tire une flèche. Une image se colle ou se dépose sur une idée.

La recherche accepte des critères : `#fait`, `#afaire`, `#voyant`, `#note`, `#lien`, `#image`, `#son`, `#durée`, `#voile`, `#tampon`, ou le nom d'un tampon ou d'un style.

## Conducteur

⌥⌘P (touche ANTENNE) déroule la carte en grand, idée par idée : à gauche l'ordre de passage et l'heure prévue de chacune, au centre le texte à dire, en haut le temps écoulé, le reste, le retard ou l'avance et l'heure de fin.

| Touche | Effet |
|---|---|
| Espace | lancer, arrêter le chronomètre |
| → ↓ / ← ↑ (ou une télécommande) | idée suivante, précédente |
| Retour | lancer, arrêter le son de l'idée |
| R, F, Échap | remettre à zéro, plein écran, revenir à la carte |

⇧⌘D donne une durée à une idée (`3`, `3:20`, `90s`, `1h15`). Sur un parent, elle vaut pour toute la branche ; un son compte pour sa propre durée. Le côté droit de la carte passe avant le gauche. Changer d'idée ou revenir à la carte ne coupe ni le son ni le chronomètre.

Un fichier audio se dépose sur une idée ; ⇧Espace l'écoute, un clic dans l'onde part de cet endroit. Le son n'est pas copié dans la carte : Ramure le retrouve s'il est déplacé, ou s'il est rangé dans le dossier de la carte.

## Mener une partie

⌘E voile une idée et sa branche : hachurées pour toi, absentes pour les joueurs. ⌥⌘J ouvre la vue des joueurs, à glisser sur le second écran (F ou double-clic pour le plein écran). Elle suit la carte en direct, sans les idées voilées, les notes, les sons ni les durées. ⇧⌘M y montre une idée en grand, avec son image ; encore ⇧⌘M revient à la carte.

⌘R lance le dé, que les joueurs ne voient pas :

- **Sur une idée qui a des enfants**, il en tire un et y va. Des enfants numérotés (`2-5 : rats`, `6-8 : rien`) forment une table ; un dé écrit dans le parent (`Rencontre 2d6`) en fixe les chances. Sinon chacun a sa chance, ou celle de son attribut `poids`.
- **Une idée marquée « fait »** est déjà sortie et ne revient pas.
- **Sans enfant**, il lance le dé écrit dans l'idée (`2d6+3`, `d20`, `d%`), sinon un d20.

Un attribut `PV : 7/10` se dessine en jauge : un clic à droite monte d'un cran, à gauche descend.

Dans le conducteur : D pour le dé, V pour voiler ou dévoiler, M pour montrer.

Une carte qui a des secrets s'exporte et s'imprime en version joueurs ; une case de l'export permet de tout garder. Le fichier `.ramure`, lui, contient toujours tout : ne le donne pas aux joueurs.

## Fichiers

`.ramure` est du JSON lisible. Ramure ouvre aussi Freeplane / FreeMind (`.mm`), OPML, Markdown et texte indenté, toujours dans une nouvelle carte : l'original n'est jamais réécrit. Export : PDF, PNG, page web, Markdown, texte, `.mm` (images dans un dossier voisin), OPML.

Repris de Freeplane : couleurs, formes, lettres, styles nommés, nuages, icônes, attributs, détails, flèches, liens internes et images locales. Les durées et les sons, que Freeplane n'a pas, y deviennent deux attributs que Ramure sait relire.

Pas repris : accolades de résumé, positions libres, formules, scripts et extensions, LaTeX, branches chiffrées, clones, rappels, styles conditionnels ou par niveau. À l'import, Ramure dit ce qu'elle a laissé de côté.

## Construire

```bash
bash build_app.sh --install
```

Les Command Line Tools suffisent. Contrôles sans fenêtre : `Ramure --selftest`. Export en ligne de commande : `Ramure --export entrée.mm sortie.pdf [--nuit]`.
