# Ramure

Cartes mentales pour macOS (12.3 et suivants, Apple Silicon et Intel). AppKit pur, sans dépendance.

L'idée centrale est un boîtier, les branches sont des câbles : le chemin du centre à l'idée choisie s'allume en orange. Chaque branche principale porte une trame tirée de son titre.

![Une carte](docs/carte.png)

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
| ⌘L, ⌘K, ⌘I | voyant, fait, note et lien |
| ⌘F, ⌘0 | chercher, voir toute la carte |

À la souris : glisser une idée emporte sa branche, double-clic pour écrire, pincer ou ⌘ + molette pour zoomer.

## Fichiers

`.ramure` est du JSON lisible. Ramure ouvre aussi Freeplane / FreeMind (`.mm`), OPML, Markdown et texte indenté, toujours dans une nouvelle carte : l'original n'est jamais réécrit. Export : PDF, PNG, Markdown, `.mm`, OPML.

Pas repris de Freeplane : flèches entre idées, images, couleurs et styles.

## Construire

```bash
bash build_app.sh --install
```

Les Command Line Tools suffisent. Contrôles sans fenêtre : `Ramure --selftest`. Export en ligne de commande : `Ramure --export entrée.mm sortie.pdf [--nuit]`.
