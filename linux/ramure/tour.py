"""Carte montrée au premier lancement : elle explique l'outil en étant l'outil."""
from .model import Idea, MindMap


def tour():
    def i(t, *kids, **k): return Idea(t, [x if isinstance(x, Idea) else Idea(x) for x in kids], **k)
    return MindMap(i("Ramure,\nune idée en appelle une autre",
        i("Écrire", "Tab : une idée enfant", "Retour : une idée sœur", "Ctrl+Maj+N part d'un modèle", "La saisie éclair note une idée depuis n'importe quelle app",
          i("Taper remplace, F2 modifie", "Échap abandonne", "Maj+Retour va à la ligne")),
        i("Ranger", "Glisser une idée emporte toute sa branche", "Maj pendant le glisser : elle reste où tu la poses", "Ctrl+clic en choisit plusieurs, Maj+glisser les entoure",
          "Ctrl+Maj+J réunit les idées choisies sous une accolade", i("Espace replie la branche", "Ctrl+1, 2, 3 règlent la profondeur")),
        i("Marquer", i("Le voyant dit « important »", lamp=True), i("Une idée faite se raye", done=True),
          i("Chaque idée a sa note", note="Ouvre la fiche avec Ctrl+I.\n\nIci tu peux écrire long, la carte reste lisible.")),
        i("Habiller", "Ctrl+T ouvre la boîte à styles", "Ctrl+J tire une flèche vers une autre idée", "Glisse ou colle une image sur une idée"),
        i("Passer à l'antenne", "Dépose un son sur une idée, Maj+Espace l'écoute", "Ctrl+Maj+D donne une durée", "Ctrl+Alt+P déroule la carte au chronomètre"),
        i("Mener une partie", "Ctrl+E voile une branche, Ctrl+Alt+J ouvre la vue des joueurs", "Ctrl+Alt+R ouvre l'écran du MJ : dés, combat, journal", "Ctrl+R tire au sort parmi les enfants",
          "Ctrl+Maj+R : pile ou face entre deux idées", "Un attribut « PV : 7/10 » devient une jauge"),
        i("Brancher, vérifier", "Ctrl+Alt+C passe en mode patch : tire un câble d'une prise à l'autre", "Ctrl+Maj+K lie une idée à une fiche ; un carré rouge dit qu'elle diverge"),
        i("Se déplacer", "La molette glisse, Ctrl+molette zoome", "Ctrl+0 cadre toute la carte", "Ctrl+F cherche, Retour passe au suivant", "Ctrl+Maj+P raconte la carte en plein écran"),
        i("Échanger", "Ouvre Freeplane, OPML, Markdown", "Exporte en PDF et PNG", "Colle un texte indenté : il devient une branche")))
