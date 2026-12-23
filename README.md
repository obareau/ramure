# Ramure

Cartes mentales pour macOS (12.3 et suivants, Apple Silicon et Intel). AppKit pur, sans dépendance.

L'idée centrale est un boîtier, les branches sont des câbles : le chemin du centre à l'idée choisie s'allume en orange. Chaque branche principale porte une trame tirée de son titre.

![Une carte](docs/carte.png)

Chaque idée peut recevoir une couleur de texte, de fond, de câble, un nuage, une forme, des tampons, une image, un détail, des attributs, une note et un lien. Des flèches relient deux idées, où qu'elles soient. Une accolade réunit plusieurs idées voisines sous un résumé. L'allure se règle idée par idée, ou d'un coup pour tout un niveau.

![La boîte à styles, réglée sur un niveau](docs/styles.jpg)

## Installer

Télécharger le zip de la [dernière version](https://github.com/obareau/ramure/releases/latest) et glisser **Ramure.app** dans Applications. L'app n'est pas notarisée par Apple : à la première ouverture, passer par Réglages Système → Confidentialité et sécurité → **Ouvrir quand même**.

Le [guide complet](docs/GUIDE.md) explique tout, pas à pas. Il est aussi dans l'app : Aide → Guide de Ramure.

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
| ⇧⌘J | réunir les idées choisies sous une accolade |
| ⌃⌥I, partout | saisie éclair |
| ⌥⌘C | mode patch |
| ⌥⌘R, ⌘R, ⇧⌘R | écran du MJ, tirer au sort, pile ou face |
| ⇧⌘K, ⌥⌘K | lier à une fiche du canon, voir ce qui diverge |
| ⌥⌘B | isoler la branche, revenir à toute la carte |
| ⌘[ et ⌘] | idée précédente, suivante |
| ⌘F, ⌥⌘F, ⇧⌘F | chercher, n'afficher que les résultats, remplacer |
| ⌘0 | voir toute la carte |

À la souris : glisser une idée emporte sa branche, double-clic pour écrire, pincer ou ⌘ + molette pour zoomer. ⌘ + clic choisit plusieurs idées, ⇧ + glisser les entoure, ⌥ + glisser tire une flèche. Une image se colle ou se dépose sur une idée. ⇧ pendant le glisser, ou la touche LIBRE, pose l'idée où on veut ; sa branche la suit.

La recherche accepte des critères : `#fait`, `#afaire`, `#voyant`, `#note`, `#lien`, `#image`, `#son`, `#durée`, `#voile`, `#canon`, `#divergence`, `#module`, `#tampon`, ou le nom d'un tampon ou d'un style.

Le jeu de rôle, le patch et l'antenne vivent dans les menus. Affichage → **Touches Jeu, Patch et Antenne** les met aussi en façade.

## Saisie éclair

![Le boîtier de saisie éclair](docs/eclair.jpg)

⌃⌥I, depuis n'importe quelle app, ouvre un petit boîtier : écrire l'idée, Retour, elle est rangée dans la branche **À ranger** de la carte du dessus. Tab choisit une autre destination. Ramure doit être ouverte ; aucune autorisation n'est demandée. Le raccourci se change ou se coupe dans le menu Ramure.

## Conducteur

⌥⌘P (menu Affichage → Conducteur) déroule la carte en grand, idée par idée : à gauche l'ordre de passage et l'heure prévue de chacune, au centre le texte à dire, en haut le temps écoulé, le reste, le retard ou l'avance et l'heure de fin.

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

⌥⌘R (menu Jeu) ouvre l'écran du MJ, sous la carte :

- **les dés**, du d4 au d%, avec nombre, bonus, avantage et désavantage ; ils ne se montrent aux joueurs que si on le demande ;
- **pile ou face** (⇧⌘R), qui départage deux idées choisies ou les deux enfants d'une idée ;
- **le combat** : initiative, tour par tour, points de vie, combattants à terre sautés ;
- **le rideau** (⇧⌘B), qui vide l'écran des joueurs le temps de préparer la suite ;
- **le journal** de la séance, à ranger dans la carte.

⌘R tire au sort parmi les enfants d'une idée, ou suit une table numérotée (`2-5 : rats`, `6-8 : rien`). Un attribut `PV : 7/10` se dessine en jauge ; `*PV : 7/10` aussi, mais les joueurs ne le voient pas.

Une carte qui a des secrets s'exporte et s'imprime en version joueurs ; une case de l'export permet de tout garder. Le fichier `.ramure`, lui, contient toujours tout : ne le donne pas aux joueurs.

## Vérifier avec le canon

Menu Canon → **Dossier du canon…** : choisir une fois le dossier de ses fiches Markdown (en-tête YAML, un coffre Obsidian convient). Ramure les lit et ne les modifie jamais. Les dossiers dont le nom commence par `.` ou `_` sont ignorés.

⇧⌘K lie une idée à une fiche ; **Reconnaître les noms de la branche** lie d'un coup toutes celles qui portent exactement le nom ou l'alias d'une seule fiche. Chaque idée liée a un voyant, à cliquer pour voir la fiche :

- **losange plein** : conforme ;
- **losange creux** : la fiche n'est pas encore canonique (son `statut`) ;
- **carré rouge ≠** : la fiche a changé depuis la dernière lecture, ou un attribut de l'idée la contredit ;
- **carré rouge ?** : la fiche n'est plus là.

Le contrôle compare les attributs aux champs du même nom, et le texte de la fiche à celui déjà lu. Il ne lit pas le sens d'une note. Une carte `.ramure` garde une copie du texte des fiches liées : à savoir avant de la donner. La version joueurs n'en contient rien.

En ligne de commande : `Ramure --canon dossier carte.ramure`.

## Patcher

Une idée devient un module dès qu'elle a un attribut `Entrées : IN, CUTOFF CV` ou `Sorties : OUT` ; le menu Patch en propose des tout faits. Tirer d'une prise à l'autre branche un câble : rouge audio, bleu CV, jaune gate, vert MIDI, deviné d'après le nom des prises ou choisi en haut de la carte. Une entrée ne reçoit qu'un câble, une sortie en alimente plusieurs.

⌥⌘C (menu Patch) met les câbles en avant et affiche leur nature. **Feuille de patch…** donne la liste à recopier, rangée par signal.

## Fichiers

`.ramure` est du JSON lisible. Ramure ouvre aussi Freeplane / FreeMind (`.mm`), OPML, Markdown et texte indenté, toujours dans une nouvelle carte : l'original n'est jamais réécrit. Export : PDF, PNG, page web, Markdown, texte, `.mm` (images dans un dossier voisin), OPML.

Repris de Freeplane : couleurs, formes, lettres, styles nommés, styles par niveau, accolades de résumé, nuages, icônes, attributs, détails, flèches, liens internes et images locales. À l'export `.mm`, l'allure est écrite sur chaque idée : elle se voit à l'identique, mais le réglage par niveau n'y est plus un réglage. Les durées et les sons, que Freeplane n'a pas, y deviennent deux attributs que Ramure sait relire.

Pas repris : positions libres d'un fichier Freeplane, formules, scripts et extensions, LaTeX, branches chiffrées, clones, rappels, styles conditionnels. À l'import, Ramure dit ce qu'elle a laissé de côté.

## Construire

```bash
bash build_app.sh --install
```

Les Command Line Tools suffisent. Contrôles sans fenêtre : `Ramure --selftest`. Export en ligne de commande : `Ramure --export entrée.mm sortie.pdf [--nuit]`.
