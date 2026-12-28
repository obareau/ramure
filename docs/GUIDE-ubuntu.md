# Guide de Ramure

Tout ce que fait Ramure, dans l'ordre où on en a besoin. Ce guide s'ouvre aussi depuis l'app : menu Aide → **Guide de Ramure** (F1).

- [Première carte](#première-carte)
- [Noter à la volée](#noter-à-la-volée)
- [Se déplacer et ranger](#se-déplacer-et-ranger)
- [Réunir et conclure](#réunir-et-conclure)
- [Habiller une idée](#habiller-une-idée)
- [Raconter sa carte](#raconter-sa-carte)
- [Mener une partie](#mener-une-partie)
- [Passer à l'antenne](#passer-à-lantenne)
- [Vérifier avec le canon](#vérifier-avec-le-canon)
- [Patcher](#patcher)
- [Fichiers](#fichiers)
- [Tous les raccourcis](#tous-les-raccourcis)

## Première carte

1. Ctrl+N ouvre une carte avec une idée au centre. Tape : le texte se remplace. Retour valide.
2. **Tab** ajoute une idée dessous, **Retour** une idée à côté.
3. Continue ainsi. Ctrl+S enregistre la première fois, ensuite tout s'enregistre seul ; Ctrl+Z annule tout, y compris un déplacement.

Pour une carte déjà écrite ailleurs, colle un texte indenté sur une idée : chaque ligne devient une branche.

### Partir d'un modèle

**Ctrl+Maj+N** (Fichier → **Nouvelle carte d'après un modèle…**) ouvre une étagère de cartes toutes prêtes. Celle que tu survoles pousse sous tes yeux ; un clic l'ouvre. Au clavier : flèches, Retour, Échap.

| Modèle | Ce qu'il y a dedans |
|---|---|
| Projet | but, étapes, moyens, risques, une jauge de budget |
| Réunion | ordre du jour, décisions, présents, à faire |
| Décision | le pour, le contre, et ce qui arrive dans chaque cas |
| Histoire | début, milieu, fin, personnages, lieux |
| Émission | un conducteur déjà minuté, à dérouler avec Ctrl+Alt+P |
| Partie de jeu | scènes, adversaires, table de rencontre, un secret voilé |

**Faire le tien** : ouvre une carte qui te sert souvent, puis Fichier → **Enregistrer comme modèle…** Il rejoint l'étagère, sous « Les tiens ».

- La nouvelle carte est une copie : changer l'une ne change pas l'autre.
- Le modèle garde les textes, styles, images et sons. Les idées cochées « fait » redeviennent à faire.
- Pour changer un modèle, ouvre-le, corrige, et enregistre-le sous le même nom.
- Clic droit sur un des tiens pour le mettre à la corbeille.

## Noter à la volée

Une idée arrive pendant que tu fais autre chose :

1. Ton raccourci, depuis n'importe quelle app. Un petit boîtier s'ouvre par-dessus. La première fois, choisis-le : menu Fichier → **Raccourci de la saisie éclair…**
2. Écris. Maj+Retour va à la ligne.
3. **Retour** range l'idée et referme. Tu n'as pas quitté ton app.

![Le boîtier de saisie éclair](eclair.png)

L'idée va dans la branche **À ranger** de la carte du dessus, créée au besoin. Le bas du boîtier dit toujours où elle ira. **Tab** change : sous l'idée choisie, ou dans une autre carte ouverte. Sans carte ouverte, Ramure en crée une, « En vrac », à enregistrer.

**Échap**, ou un clic ailleurs, referme sans perdre le texte : il est là à la prochaine ouverture, tant que Ramure reste ouverte. Une adresse web seule devient un lien.

Le raccourci est rangé parmi ceux de GNOME et marche même si Ramure est fermée. Sur un autre bureau, crée toi-même un raccourci qui lance `ramure --eclair`.

## Se déplacer et ranger

- **Glisser le fond** ou deux doigts : se déplacer. **Pincer**, ou Ctrl + molette : zoomer. **Ctrl+0** : tout voir.
- **Glisser une idée** emporte sa branche et la range là où tu la lâches.
- **Poser où on veut** : garde Maj appuyé pendant le glisser, ou allume **LIBRE** (Ctrl+Alt+L). L'idée reste où tu la lâches, sa branche la suit, et son parent ne change pas. La lâcher loin de tout fait pareil ; la lâcher sur une autre idée l'y range.
- **Remettre à sa place** (menu Idée) rend une idée à la disposition automatique ; **Tout remettre en place** (menu Affichage) le fait pour toute la carte. Une idée posée à la main peut en couvrir une autre : c'est toi qui décides.
- **Ctrl + clic** choisit plusieurs idées, **Maj + glisser** les entoure.
- **Espace** replie une branche, **Ctrl+1** à **Ctrl+3** règlent la profondeur visible.
- **Ctrl+Alt+B** isole une branche ; la même touche revient à toute la carte.
- **Ctrl+F** cherche. La loupe propose des critères : `#fait`, `#afaire`, `#voyant`, `#note`, `#lien`, `#image`, `#son`, `#durée`, `#voile`, `#canon`, `#divergence`, `#module`, `#tampon`. Le nom d'un tampon ou d'un style marche aussi.

## Réunir et conclure

Une accolade réunit plusieurs idées voisines et leur donne une conclusion.

1. Choisis les idées : Ctrl + clic, ou Maj + glisser autour. La première et la dernière suffisent, celles du milieu sont prises avec.
2. **Ctrl+Maj+J**, ou la touche **RÉUNIR**.
3. Écris le résumé, Retour.

Le résumé est une idée comme les autres : Tab lui donne une suite, il se colore, se replie, se note.

- **Ajouter une idée au groupe** : Retour sur une idée déjà réunie, ou glisse une idée entre deux autres du groupe.
- **En sortir une** : glisse-la ailleurs, ou Ctrl + flèche jusqu'à dépasser le bord.
- **Déplacer tout le groupe** : choisis le résumé, puis Ctrl + flèche haut ou bas. Pour l'emporter ailleurs, choisis toutes ses idées et glisse-les : le résumé suit.
- **Réunir des groupes** : choisis leurs résumés, puis Ctrl+Maj+J.
- **Défaire** : menu Idée → **Défaire l'accolade**. Le résumé reste, en idée ordinaire.

Les idées réunies doivent avoir le même parent et être du même côté. Une accolade peut en contenir une autre, mais pas la couper.

## Habiller une idée

- **Ctrl+T** ouvre la boîte à styles : couleurs, formes, lettres, tampons.
- **Tout un niveau d'un coup** : en haut de la boîte, choisis le bouton de droite. Il porte le nom du niveau de l'idée choisie : centre, branches, idées ou détails. Couleurs, forme et lettres s'appliquent alors à toutes ses idées, y compris celles à venir.
- **Ctrl+I** ouvre la fiche : note longue, détail affiché sous le texte, attributs, lien.
- **Ctrl+J** tire une flèche vers une autre idée.
- Une image ou un fichier audio se dépose directement sur une idée.

![La boîte à styles, réglée sur un niveau](styles.png)

En mode niveau :

- **COMME L'IDÉE** donne à tout le niveau l'habit de l'idée choisie. Le plus simple : habille une idée, puis clique là.
- **TOUT ALIGNER** efface les habits particuliers du niveau, pour que toutes ses idées se ressemblent.
- **⌫** rend au niveau l'allure de départ.

Le plus précis l'emporte : l'habit de l'idée, puis son style nommé, puis celui du niveau. Une idée qui change de niveau change donc d'habit, sauf ce qu'on lui a donné en propre. « Détails » vaut pour tout ce qui est plus profond.

Un attribut s'écrit `Nom : valeur`, un par ligne. S'il a la forme `PV : 7/10`, il devient une jauge : un clic à droite monte d'un cran, à gauche descend.

## Raconter sa carte

**Ctrl+Maj+P** (Affichage → **Raconter la carte**) passe en plein écran. La vue va d'une idée à l'autre, dans l'ordre de la carte ; le reste s'assombrit. À la fin, elle recule et montre la carte entière.

| Touche | Effet |
|---|---|
| →, Espace, Retour, clic | idée suivante |
| ←, clic droit | idée précédente |
| ↓, ↑ | branche suivante, branche précédente |
| Début, Fin | le centre, la carte entière |
| Échap | revenir à la carte, là où tu l'avais laissée |

Une télécommande de présentation qui envoie Page suivante et Page précédente convient aussi. Le filet orange, en bas, dit où tu en es.

- **Une branche repliée** ne raconte que son titre : replie ce que tu veux passer vite.
- **Une branche isolée** (Ctrl+Alt+B) se raconte seule.
- **Les idées voilées** n'apparaissent pas. Les notes, les sons et les durées non plus.
- **Le papier**, noir ou ivoire, est celui de la carte.

Pour parler au chronomètre avec ton texte sous les yeux, prends plutôt le [conducteur](#passer-à-lantenne).

## Mener une partie

### Avant la séance

1. Une branche par lieu, par scène ou par personnage.
2. **Voile** (Ctrl+E) ce que les joueurs ne doivent pas savoir. L'idée est hachurée pour toi, absente pour eux, avec toute sa branche.
3. Mets tes textes dans les notes (Ctrl+I) : les joueurs ne les voient jamais.
4. Donne aux adversaires `Init : +2` et `*PV : 12/12`. **L'étoile devant un nom d'attribut le réserve au MJ.** Sans étoile, les joueurs voient la jauge.
5. Prépare tes tables aléatoires, comme plus bas.

### L'écran du MJ

Ctrl+Alt+R, ou menu Jeu → **Écran du MJ**, ouvre un pupitre sous la carte.

Pour garder les touches de jeu en façade : Affichage → **Touches Jeu, Patch et Antenne**.

![L'écran du MJ pendant un combat](mj.png)

À gauche les dés, au centre le combat, à droite le journal.

### Lancer un dé

- **Clique sur un dé** du pupitre. Dessous, le nombre de dés, le bonus, et DÉSAV. ou AVANT. : deux dés, on garde le plus bas ou le plus haut.
- **Jeu → Lancer des dés…** accepte une formule : `2d6+3`, `d20`, `d%`.
- **Ctrl+R** (TIRER) lance le dé écrit dans l'idée choisie : une idée « Dégâts 2d6+1 » est un bouton.

Le résultat n'est visible que de toi. Avec **DÉS VUS**, il s'affiche aussi en grand chez les joueurs. Si l'idée tirée est voilée, ils voient le nombre mais pas son nom.

### Choisir entre deux branches

**Ctrl+Maj+R** lance une pièce. Pile désigne la première idée, face la seconde, et la carte va à celle qui gagne :

- **l'idée choisie a deux enfants** : la pièce les départage ;
- **deux idées choisies** (Ctrl + clic), n'importe où dans la carte : la pièce choisit entre elles ;
- **sinon** : une simple pièce.

Avec plus de deux idées, Ctrl+R tire au sort entre elles, ou entre les enfants de l'idée.

### Tables aléatoires

Une idée `Rencontre d6` dont les enfants sont numérotés est une table :

```
Rencontre d6
    1-3 : un chat
    4-5 : une patrouille
    6 : la lumière s'éteint
```

Ctrl+R lance le dé et va à la bonne ligne. `2d6` rend les extrêmes rares, comme à la table. Sans numéros, chaque enfant a la même chance, ou celle de son attribut `poids`.

Une idée marquée « fait » (Ctrl+K) est déjà sortie et ne revient pas : pratique pour un paquet de cartes ou une liste de noms.

### Combat

1. Choisis les combattants, ou l'idée qui les contient, puis **COMBAT**. Chacun lance d20 + `Init`.
2. La file se range d'elle-même, celui qui joue en premier. **Ctrl+Maj+T** (SUIVANT) passe au tour d'après et va à son idée.
3. Clique sur l'**initiative** pour écrire le résultat annoncé par un joueur.
4. Clique sur les **points** pour les changer : `-5` retire, `+3` rend, `8` fixe.
5. À zéro, le combattant est à terre et son tour est sauté.

Des renforts ? Choisis-les, puis COMBAT : ils entrent sans déranger le tour en cours. **FIN** termine.

L'ordre du combat n'est pas enregistré : si tu fermes la carte, il est perdu. Les points, eux, sont dans la carte.

### Ce que voient les joueurs

![La même carte, vue par les joueurs](joueurs.png)

- **Ctrl+Alt+J** ouvre leur vue, à mettre sur le second écran (F ou double-clic pour le plein écran). Elle suit la carte en direct, sans idées voilées, notes, sons, durées, ni attributs à étoile.
- **Ctrl+Maj+M** y montre l'idée choisie en grand, avec son image. Si elle est voilée, Ramure demande d'abord.
- **Ctrl+Maj+B** tire le **rideau** : leur écran ne montre plus rien pendant que tu prépares la suite. Montrer une idée le rouvre.
- **Ctrl+E** sur une idée voilée la dévoile. Ses voisines restent cachées.

### Le journal

Lancers, idées dévoilées ou montrées, dégâts et tours s'inscrivent à droite, avec l'heure. **RANGER** en fait une idée voilée de la carte : le compte rendu de la séance est déjà commencé. Un journal qui n'est pas rangé disparaît quand la carte se ferme.

### Mener depuis le conducteur

Pour une partie très écrite, Ctrl+Alt+P déroule la carte scène par scène. Là, une lettre suffit : **D** le dé, **P** pile ou face, **V** voiler ou dévoiler, **M** montrer, **N** le rideau.

### Donner la carte aux joueurs

Exporte-la : s'il y a des idées voilées, Ramure propose d'office la version joueurs. Ne donne pas le fichier `.ramure` lui-même : il contient tout.

## Passer à l'antenne

- **Ctrl+Maj+D** donne une durée à une idée : `3`, `3:20`, `90s`, `1h15`. Sur un parent, elle vaut pour toute la branche.
- Un son déposé compte pour sa propre durée. **Maj+Espace** l'écoute.
- **Ctrl+Alt+P** ouvre le conducteur : ordre de passage, texte à dire, temps écoulé, retard ou avance, heure de fin.
- Dans le conducteur : Espace lance le chronomètre, les flèches (ou une télécommande) changent d'idée, Retour joue le son, R remet à zéro, F met en plein écran, Échap revient à la carte.

Le son n'est pas copié dans la carte. Garde-le dans le même dossier qu'elle pour ne jamais le perdre.

## Vérifier avec le canon

1. Menu Canon → **Dossier du canon…** : choisis une fois le dossier de tes fiches Markdown. Ramure les lit, sans jamais les modifier.
2. **Ctrl+Maj+K** lie une idée à une fiche. **Reconnaître les noms de la branche** lie d'un coup celles qui portent exactement le nom ou l'alias d'une fiche.
3. Clique sur le voyant pour voir la fiche et ce qui diverge.

| Voyant | Sens |
|---|---|
| losange plein | conforme |
| losange creux | la fiche n'est pas encore canonique |
| carré rouge ≠ | la fiche a changé, ou un attribut de l'idée la contredit |
| carré rouge ? | la fiche n'est plus là |

Le contrôle compare les attributs et le texte des fiches ; il ne comprend pas le sens d'une note. Une carte liée garde une copie du texte des fiches.

## Patcher

1. Menu Patch → **Ajouter un module**, ou donne des prises à une idée avec **Prises du module…**
2. **Ctrl+Alt+C** passe en mode patch. Tire d'une prise à l'autre.
3. **Feuille de patch…** donne la liste à recopier.

![Un patch](patch.png)

Rouge : audio. Bleu : CV. Jaune : gate. Vert : MIDI. Le type est deviné d'après le nom des prises, ou choisi en haut de la carte. Une entrée ne reçoit qu'un câble.

## Fichiers

- **Ouvrir** : `.ramure`, Freeplane et FreeMind (`.mm`), OPML, Markdown, texte indenté. Un import devient toujours une nouvelle carte : l'original n'est jamais modifié.
- **Exporter** : PDF, PNG, GIF animé, page web, Markdown, texte, `.mm`, OPML.

### La carte qui pousse

![Une carte qui se construit toute seule](pousse-jour.gif)

Fichier → Exporter → **Carte qui pousse, GIF animé…** : la carte se construit branche après branche, puis reste affichée trois secondes et recommence.

- **L'ordre** est celui de la carte, de haut en bas : d'abord le côté droit, puis le gauche. Les flèches arrivent dès que leurs deux idées sont là.
- **Le papier**, noir ou ivoire, est celui de l'écran.
- **Une branche repliée** reste repliée. Sur une grande carte, replie ce qui n'est pas utile : le reste sera plus lisible.
- **Les idées voilées** n'y sont pas, sauf si tu choisis « Tout exporter ».

## Tous les raccourcis

| Touche | Effet |
|---|---|
| Tab, Retour, Maj+Retour | enfant, sœur après, sœur avant |
| F2, Ctrl+Retour | modifier le texte |
| Échap | abandonner |
| flèches, Ctrl + flèches | se déplacer, déplacer la branche |
| Espace, Ctrl+1 à Ctrl+3, Ctrl+Alt+0 | replier, profondeur, tout déplier |
| Ctrl+L, Ctrl+K, Ctrl+I | voyant, fait, fiche |
| Ctrl+T, Ctrl+B, Ctrl+J | styles, gras, flèche |
| Ctrl+D, Ctrl+Alt+B | dupliquer, isoler la branche |
| Ctrl+F, Ctrl+Alt+F, Ctrl+Maj+F | chercher, filtrer, remplacer |
| ton raccourci, depuis toute app | saisie éclair |
| Ctrl+Maj+J | réunir les idées choisies sous une accolade |
| Maj pendant le glisser, Ctrl+Alt+L | poser une idée où on veut |
| Alt+←, Alt+→, Ctrl+0 | idée précédente, suivante, tout voir |
| Ctrl+Maj+P | raconter la carte |
| Ctrl+Alt+R | écran du MJ |
| Ctrl+R, Ctrl+Maj+R | tirer au sort ou lancer, pile ou face |
| Ctrl+Maj+T | tour suivant |
| Ctrl+E | voiler, dévoiler |
| Ctrl+Alt+J, Ctrl+Maj+M, Ctrl+Maj+B | vue des joueurs, montrer en grand, rideau |
| Ctrl+Alt+P, Ctrl+Maj+D, Maj+Espace | conducteur, durée, écouter |
| Ctrl+Maj+K, Ctrl+Alt+K | lier au canon, voir la fiche |
| Ctrl+Alt+C | mode patch |
