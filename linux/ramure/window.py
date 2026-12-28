"""La fenêtre d'une carte : façade, papier, fiche, écran du MJ. Et le fichier qui va avec."""
import os
import re
from datetime import datetime

from PyQt6.QtCore import QEvent, QMarginsF, QRectF as R, QStandardPaths, QTimer, QUrl, Qt
from PyQt6.QtGui import QAction, QDesktopServices, QIcon, QKeySequence, QPageLayout, QPainter, QPixmap
from PyQt6.QtWidgets import QApplication, QDialog, QFileDialog, QFrame, QLineEdit, QMainWindow, QMenu, QScrollArea, QTextEdit, QWidget

from . import dialogs, export, models, patch, sound, stamps
from .canon import Library, vault
from .canvas import Canvas, beep
from .conductor import Conductor
from .deck import Deck, Tray
from .dice import Combat, Dice, Gauge, Journal, Throw
from .editor import Editor
from .model import SIGNALS, Failure, Idea, MindMap, bare, flat, lines
from .panels import Header, KeyCap, NotePanel, attributes
from .players import Players
from .prefs import prefs
from .rundown import clock, parse
from .story import Story, Teller
from .theme import INKS, css, disc
from .toolbox import Toolbox

LABELS = {"audio": "Audio", "cv": "CV", "gate": "Gate", "midi": "MIDI"}
TOKENS = [("Faites", "#fait"), ("À faire", "#afaire"), ("Voyant allumé", "#voyant"), ("Avec note", "#note"), ("Avec lien", "#lien"), ("Avec image", "#image"), ("Voilées", "#voile"),
          ("Liées au canon", "#canon"), ("Qui divergent du canon", "#divergence"), ("Modules", "#module"), ("Avec son", "#son"), ("Avec durée", "#durée"), ("Avec tampon", "#tampon")]


def matcher(q):
    """Du texte, des critères « #fait », « #voyant », « #note »…, ou le nom d'un tampon ou d'un style."""
    words = q.split()
    tokens = [bare(w[1:]) for w in words if w.startswith("#") and len(w) > 1]
    text = bare(" ".join(w for w in words if not w.startswith("#")))
    tests = {"fait": lambda i: i.done, "afaire": lambda i: not i.done, "voyant": lambda i: i.lamp, "note": lambda i: i.note, "lien": lambda i: i.link, "image": lambda i: i.picture,
             "voile": lambda i: i.secret, "canon": lambda i: i.canon, "divergence": lambda i: i.canon and vault.state(i).off, "module": patch.jacks, "son": lambda i: i.sound,
             "duree": lambda i: i.time is not None, "tampon": lambda i: i.icons}
    def named(t): return lambda i: any(t in bare(n).replace(" ", "") for n in [stamps.label(k) for k in i.icons] + i.icons + [i.style or ""])
    checks = [tests.get(t) or named(t) for t in tokens]
    def match(i): return all(c(i) for c in checks) and (not text or text in bare("\n".join([i.text, i.detail, i.note, i.link] + [x for a in i.attributes for x in (a.name, a.value)])))
    return match


class Board(QWidget):
    def __init__(self, arrange): super().__init__(); self.arrange = arrange
    def resizeEvent(self, _): self.arrange()


class Window(QMainWindow):
    def __init__(self, app, m, path=None, changed=False):
        super().__init__()
        self.app, self.path, self.stamp, self.opened, self.stuck, self.draft = app, None, None, m, False, app.new_draft()
        self.editor = e = Editor()
        self.canvas, self.note, self.toolbox = Canvas(e), NotePanel(e), Toolbox(e)
        self.conductor = self.players = self.fight = self.teller = None
        self.journal, self.open_dice, self.filtering = Journal(), False, False
        self.found, self.at, self.asked, self.trail, self.place = [], -1, "", [], -1
        self.setMinimumSize(1050, 560)
        self.setAttribute(Qt.WidgetAttribute.WA_DeleteOnClose)
        self.scroll = QScrollArea()
        self.scroll.setWidget(self.toolbox)
        self.scroll.setFrameShape(QFrame.Shape.NoFrame)
        self.scroll.setHorizontalScrollBarPolicy(Qt.ScrollBarPolicy.ScrollBarAlwaysOff)
        self.scroll.setStyleSheet("QScrollArea{background:#1B1A18}")
        self.scroll.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self._keys()
        self.deck, self.tray = Deck(self), Tray()
        self.deck.cast.connect(lambda d, k: self.cast(Throw.free(d, k)))
        self.deck.flip.connect(self.flip_coin)
        self.deck.strip.pick.connect(self.canvas.go)
        self.deck.strip.score.connect(self.ask_score)
        self.deck.strip.life.connect(self.ask_life)
        self.board = Board(self.arrange)
        for w in (self.canvas, self.note, self.scroll, self.header, self.deck, self.tray): w.setParent(self.board)
        self.tray.hide()
        self.setCentralWidget(self.board)
        self.actions_ = {}
        self._menus()

        c = self.canvas
        c.night, c.home, c.lost, c.open_card = prefs.on("nuit"), self.home, self.find_sound, self.show_card
        c.zoomed, c.writing, c.edit_arrow = self.numbers, self.clear_search, lambda _: self.label_arrow()
        c.context_menu, c.arrow_menu = lambda: self._ready(self.idea_menu), lambda: self._ready(self.arrow_menu_)
        e.changed, e.selected, e.finish_typing = self._changed, self._selected, self._finish
        self.note.left.connect(c.setFocus)
        vault.ready.connect(self.refresh)
        sound.player.failed.connect(self._broken)
        self.saver = QTimer(self, interval=2000, singleShot=True)
        self.saver.timeout.connect(self.autosave)
        e.load(m)
        if path: self._at(path)
        if changed: e.dirty()
        size = prefs.get("fenetre")
        self.resize(*(map(int, size.split("x")) if isinstance(size, str) and "x" in size else (1240, 800)))
        self._title()
        c.setFocus()

    def _keys(self):
        K, s = KeyCap, self
        s.child_key = K("turn", "ENFANT", "Ajouter une idée sous celle-ci (Tab)", s.canvas.add_child)
        s.sister_key = K("plus", "SŒUR", "Ajouter une idée au même niveau (Retour)", s.canvas.add_sibling)
        s.link_key = K("link", "RELIER", "Tirer une flèche vers une autre idée (Ctrl+J, ou Alt + glisser)", s.link_ideas)
        s.brace_key = K("brace", "RÉUNIR", "Réunir les idées choisies sous une accolade et écrire leur résumé (Ctrl+Maj+J)", s.summarize)
        s.lamp_key = K("bulb", "VOYANT", "Allumer le voyant : important (Ctrl+L)", s.toggle_lamp)
        s.done_key = K("check", "FAIT", "Marquer comme fait (Ctrl+K)", s.toggle_done)
        s.fold_key = K("fold", "REPLIER", "Replier ou déplier la branche (Espace)", s.toggle_fold)
        s.free_key = K("hand", "LIBRE", "Pose libre : une idée glissée reste où on la lâche (Ctrl+Alt+L). Sans cette touche : Maj pendant le glisser", s.toggle_loose)
        s.sides_key = K("sides", "2 CÔTÉS", "Branches des deux côtés, ou toutes à droite", s.toggle_sides)
        s.fit_key = K("frame", "CADRER", "Voir toute la carte (Ctrl+0)", s.canvas.fit)
        s.style_key = K("palette", "STYLES", "Couleurs, formes et tampons (Ctrl+T)", s.toggle_styles)
        s.note_key = K("note", "NOTE", "Ouvrir la fiche : note et lien (Ctrl+I)", s.toggle_note)
        s.night_key = K("moon", "NUIT", "Papier noir ou ivoire (Ctrl+Alt+N)", s.toggle_night)
        s.veil_key = K("eye", "VOILE", "Cacher la branche aux joueurs et aux exports, ou la dévoiler (Ctrl+E)", s.toggle_veil)
        s.deck_key = K("die", "MJ", "Écran du MJ : dés, pile ou face, combat, vue des joueurs, journal (Ctrl+Alt+R)", s.toggle_deck)
        s.patch_key = K("cable", "PATCH", "Mode patch : tirer des câbles audio, CV, gate et MIDI entre les prises (Ctrl+Alt+C)", s.toggle_patch)
        s.air_key = K("waves", "ANTENNE", "Conducteur : dérouler la carte en grand, au chronomètre (Ctrl+Alt+P)", s.toggle_conductor)
        s.extra_keys = [s.veil_key, s.deck_key, s.patch_key, s.air_key]
        s.header = Header([[s.child_key, s.sister_key, s.link_key, s.brace_key], [s.lamp_key, s.done_key, s.fold_key], [s.free_key, s.sides_key, s.fit_key], [s.style_key, s.note_key, s.night_key], s.extra_keys])
        f = s.header.search
        f.textChanged.connect(s.find_hits)
        f.next.connect(s.next_hit)
        f.leave.connect(s.canvas.setFocus)
        f.quit.connect(lambda: (s.clear_search(), s.canvas.setFocus()))
        loupe = QPixmap(32, 32)
        loupe.fill(Qt.GlobalColor.transparent)
        p = QPainter(loupe)
        stamps.symbol(p, "loupe", R(4, 4, 24, 24), css("#B8B0A2"))
        p.end()
        a = f.addAction(QIcon(loupe), QLineEdit.ActionPosition.LeadingPosition)
        a.setToolTip("Filtre et critères")
        a.triggered.connect(lambda: s._ready(s.search_menu).popup(f.mapToGlobal(f.rect().bottomLeft())))

    # menus

    def _menus(self):
        s, c, A = self, self.canvas, self.app
        def act(name, text, f, *keys, check=False):
            a = QAction(text, s)
            if keys: a.setShortcuts([QKeySequence(k) for k in keys])
            a.setCheckable(check)
            a.triggered.connect(lambda _=False: f())
            s.actions_[name] = a
            return a
        def menu(t, *items):
            m = QMenu(t, s)
            for i in items: m.addSeparator() if i is None else m.addMenu(i) if isinstance(i, QMenu) else m.addAction(i)
            m.aboutToShow.connect(s.states)
            return m
        def ink(css_):
            q = QPixmap(28, 28)
            q.fill(Qt.GlobalColor.transparent)
            p = QPainter(q)
            p.setRenderHint(QPainter.RenderHint.Antialiasing)
            disc(p, R(q.rect()).center(), 12, css(css_))
            p.end()
            return QIcon(q)
        def signals(t, none, f, key):
            l = [act(f"{key}:{k or ''}", LABELS[k] if k else none, lambda k=k: f(k), check=True) for k in (None, *SIGNALS)]
            return menu(t, *l)

        s.idea_menu = menu("&Idée", act("child", "Ajouter un enfant (Tab)", c.add_child), act("sister", "Ajouter une sœur (Retour)", c.add_sibling), act("edit", "Modifier le texte (F2)", c.edit),
            act("duplicate", "Dupliquer la branche", s.duplicate, "Ctrl+D"), None,
            act("link", "Relier par une flèche", s.link_ideas, "Ctrl+J"), act("brace", "Réunir sous une accolade", s.summarize, "Ctrl+Shift+J"), act("unbrace", "Défaire l'accolade", s.drop_brace),
            act("image", "Ajouter une image…", s.insert_image, "Ctrl+Shift+I"), act("no_image", "Retirer l'image", s.remove_image), None,
            act("sound", "Ajouter un son…", s.insert_sound, "Ctrl+Shift+A"), act("play", "Écouter le son", lambda: c.listen(s.editor.selection)), act("no_sound", "Retirer le son", s.remove_sound),
            act("time", "Durée prévue…", s.set_time, "Ctrl+Shift+D"), None,
            act("veil", "Voiler", s.toggle_veil, "Ctrl+E", check=True), act("lamp", "Voyant", s.toggle_lamp, "Ctrl+L", check=True), act("done", "Fait", s.toggle_done, "Ctrl+K", check=True),
            act("note", "Fiche : note, détail, attributs, lien", s.toggle_note, "Ctrl+I", check=True), act("open_link", "Ouvrir le lien", lambda: c.follow_link(s.editor.current.link), "Ctrl+Shift+O"),
            act("address", "Copier l'adresse de l'idée", lambda: s._clip("#" + s.editor.selection)), None,
            act("fold", "Replier la branche", s.toggle_fold), act("isolate", "Isoler la branche", lambda: c.isolate(None if c.focus else s.editor.selection), "Ctrl+Alt+B"),
            act("to_map", "Ouvrir la branche dans une nouvelle carte", s.branch_to_map), None,
            act("up", "Monter", lambda: s.shift(-1), "Ctrl+Up"), act("down", "Descendre", lambda: s.shift(1), "Ctrl+Down"), act("left", "Déplacer vers la gauche", lambda: s.toward(-1), "Ctrl+Left"),
            act("right", "Déplacer vers la droite", lambda: s.toward(1), "Ctrl+Right"), act("back_place", "Remettre à sa place", s.put_back), act("sort", "Trier les enfants", s.sort),
            act("split", "Scinder par lignes", s.split), act("join", "Fusionner les idées choisies", s.join), None, act("delete", "Supprimer (Suppr)", c.delete))
        colors = menu("Couleur", act("arrow_color", "Couleur de la carte", lambda: s.arrow_set("Couleur de la flèche", color=None)), None)
        for h, n in INKS:
            a = act("ink" + h, n, lambda h=h: s.arrow_set("Couleur de la flèche", color=h))
            a.setIcon(ink(h))
            colors.addAction(a)
        s.arrow_menu_ = menu("Flèche", act("arrow_text", "Texte…", s.label_arrow), act("arrow_flip", "Inverser", s.reverse_arrow), act("arrow_both", "Double sens", s.both_arrow, check=True), colors,
                             signals("Câble", "Simple flèche", s.cable_kind, "cable"), None, act("arrow_delete", "Supprimer la flèche", c.delete))
        s.search_menu = menu("Chercher", act("filter", "N'afficher que les résultats", s.toggle_filter, "Ctrl+Alt+F", check=True), None, *(act("token" + t, n, lambda t=t: s.add_token(t)) for n, t in TOKENS))
        s.recent = menu("Ouvrir l'élément récent")
        s.recent.aboutToShow.connect(lambda: A.fill_recent(s.recent))
        # Sur un clavier français, les chiffres sont en majuscule : on accepte aussi la touche seule.
        def level(n, *k): return act(f"level{n}", "Tout déplier" if n == 0 else f"Afficher {n} niveau{'x' if n > 1 else ''}", lambda: s.levels(n), *k)
        bar = self.menuBar()
        for m in (
            menu("&Fichier", act("new", "Nouvelle carte", A.new, "Ctrl+N"), act("models", "Nouvelle carte d'après un modèle…", A.show_models, "Ctrl+Shift+N"), act("open", "Ouvrir…", lambda: A.ask_open(s), "Ctrl+O"), s.recent, None,
                 act("flash", "Saisie éclair", A.flash_toggle), act("hotkey", "Raccourci de la saisie éclair…", lambda: A.set_hotkey(s)), None,
                 act("save", "Enregistrer", s.save, "Ctrl+S"), act("save_as", "Enregistrer sous…", s.save_as, "Ctrl+Shift+S"), act("copy_map", "Dupliquer la carte", lambda: A.add(s.settled().copy(), changed=True)),
                 act("save_model", "Enregistrer comme modèle…", s.save_model), act("revert", "Revenir à la version d'ouverture", s.revert), None,
                 menu("Exporter", *(act("export:" + k, n + "…", lambda k=k: s.export(k)) for k, n in export.KINDS)), act("print", "Imprimer…", s.print_map, "Ctrl+P"), None,
                 act("close", "Fermer", s.close, "Ctrl+W"), act("quit", "Quitter Ramure", A.quit_all, "Ctrl+Q")),
            menu("É&dition", act("undo", "Annuler", lambda: s.undo(True), "Ctrl+Z"), act("redo", "Rétablir", lambda: s.undo(False), "Ctrl+Shift+Z", "Ctrl+Y"), None,
                 act("cut", "Couper", lambda: s.edit("cut"), "Ctrl+X"), act("copy", "Copier", lambda: s.edit("copy"), "Ctrl+C"), act("paste", "Coller", lambda: s.edit("paste"), "Ctrl+V"),
                 act("all", "Tout sélectionner", lambda: s.edit("selectAll"), "Ctrl+A"), None, act("find", "Chercher", s.start_search, "Ctrl+F"), s.actions_["filter"], act("replace", "Remplacer…", s.replace_text, "Ctrl+Shift+F", "Ctrl+H")),
            s.idea_menu,
            menu("&Style", act("styles", "Boîte à styles", s.toggle_styles, "Ctrl+T", check=True), None, act("bold", "Gras", s.toolbox.bold, "Ctrl+B"),
                 act("bigger", "Texte plus grand", lambda: s.toolbox.bigger(1), "Ctrl+Alt++", "Ctrl+Alt+="), act("smaller", "Texte plus petit", lambda: s.toolbox.bigger(-1), "Ctrl+Alt+-"), None,
                 act("rainbow", "Une couleur par branche", s.toolbox.rainbow), act("clear", "Effacer la mise en forme", s.toolbox.clear)),
            menu("&Canon", act("canon", "Lier à une fiche…", s.link_canon, "Ctrl+Shift+K"), act("match", "Reconnaître les noms de la branche", s.match_canon), act("card", "Voir la fiche et ce qui diverge", lambda: s.show_card(s.editor.selection), "Ctrl+Alt+K"),
                 act("no_canon", "Délier", s.unlink_canon), None, act("vault", "Dossier du canon…", s.choose_vault), act("reread", "Relire le dossier", vault.reload)),
            menu("&Patch", act("patch", "Mode patch", s.toggle_patch, "Ctrl+Alt+C", check=True), signals("Prochain câble", "Deviner", s.set_signal, "signal"), None,
                 menu("Ajouter un module", *(act(f"module{k}", m[0], lambda m=m: s.add_module(m)) for k, m in enumerate(patch.MODULES))), act("jacks", "Prises du module…", s.edit_jacks), None, act("sheet", "Feuille de patch…", s.patch_sheet)),
            menu("&Jeu", act("deck", "Écran du MJ", s.toggle_deck, "Ctrl+Alt+R", check=True), None, act("roll", "Tirer au sort, lancer le dé écrit", s.roll_dice, "Ctrl+R"), act("coin", "Pile ou face", s.flip_coin, "Ctrl+Shift+R"),
                 act("formula", "Lancer des dés…", s.roll_formula), None, act("combat", "Entrer en combat", s.enter_combat), act("turn", "Tour suivant", s.next_turn, "Ctrl+Shift+T"), act("end", "Finir le combat", s.end_combat),
                 act("gauge", "Ajouter une jauge…", s.add_gauge), None, s.actions_["veil"], act("players", "Vue des joueurs", s.toggle_players, "Ctrl+Alt+J", check=True),
                 act("big", "Montrer en grand aux joueurs", s.show_big, "Ctrl+Shift+M", check=True), act("curtain", "Rideau sur l'écran des joueurs", s.toggle_curtain, "Ctrl+Shift+B", check=True),
                 act("open_dice", "Montrer les lancers aux joueurs", s.toggle_open_dice, check=True), None, act("journal", "Ranger le journal dans la carte", s.keep_journal)),
            menu("&Affichage", act("story", "Raconter la carte", s.tell_story, "Ctrl+Shift+P"), act("conductor", "Conducteur", s.toggle_conductor, "Ctrl+Alt+P", check=True), None,
                 act("fit", "Voir toute la carte", c.fit, "Ctrl+0", "Ctrl+À"), act("zoom_in", "Agrandir", lambda: c.zoom(1.25, animated=True), "Ctrl++", "Ctrl+="), act("zoom_out", "Réduire", lambda: c.zoom(0.8, animated=True), "Ctrl+-"), None,
                 act("back", "Idée précédente", lambda: s.travel(-1), "Alt+Left", "Ctrl+["), act("forward", "Idée suivante", lambda: s.travel(1), "Alt+Right", "Ctrl+]"), None,
                 level(1, "Ctrl+1", "Ctrl+&"), level(2, "Ctrl+2", "Ctrl+É"), level(3, "Ctrl+3", 'Ctrl+"'), level(0, "Ctrl+Alt+0", "Ctrl+Alt+À"), None,
                 act("loose", "Pose libre", s.toggle_loose, "Ctrl+Alt+L", check=True), act("all_back", "Tout remettre en place", s.put_all_back), act("sides", "Branches des deux côtés", s.toggle_sides, check=True), None,
                 act("extras", "Touches Jeu, Patch et Antenne", s.toggle_extras, check=True), act("night", "Papier de nuit", s.toggle_night, "Ctrl+Alt+N", check=True), None, act("full", "Plein écran", s.full, "F11", check=True)),
            menu("Aid&e", act("guide", "Guide de Ramure", A.show_guide, "F1"), act("tour", "Carte de découverte", A.show_tour), None, act("about", "À propos de Ramure", lambda: A.about(s)))): bar.addMenu(m)
        for a in s.actions_.values(): s.addAction(a)

    def _ready(self, m): self.states(); return m

    def states(self):
        """Ce qui est possible et ce qui est actif, pour les menus et leurs raccourcis."""
        e, c, a = self.editor, self.canvas, self.actions_
        i = e.current
        root, here, air = i.id == e.map.root.id, self.here, self.conducting
        chosen = [e.map.find(x) for x in e.chosen]
        w, p, pl = e.map.arrow(c.arrow), self.players, sound.player
        typing = isinstance(QApplication.focusWidget(), (QTextEdit, QLineEdit))
        can = {"fold": not root and i.children, "isolate": c.focus or not root, "unbrace": any(x.gathers for x in chosen), "no_image": i.picture, "play": i.sound, "no_sound": i.sound, "open_link": i.link,
               "duplicate": not root, "brace": not root, "sort": len(i.children) > 1, "split": not root and "\n" in i.text, "join": len(chosen) > 1, "back_place": any(x.spot for x in chosen),
               "all_back": any(x.spot for x in e.map.root.all()), "card": i.canon, "no_canon": i.canon, "reread": vault.root, "turn": self.fight, "end": self.fight, "journal": self.journal.lines,
               "arrow_flip": not (w and w.kind), "arrow_both": not (w and w.kind), "back": self.place > 0, "forward": self.place + 1 < len(self.trail), "revert": e.map != self.opened,
               # Pendant la frappe, Ctrl + flèches appartient au texte.
               **dict.fromkeys(("up", "down", "left", "right"), not root and not typing)}
        # La carte est cachée par le conducteur : rien ne doit la modifier à l'aveugle.
        free = {"conductor", "new", "models", "open", "flash", "hotkey", "save", "save_as", "close", "quit", "full", "guide", "tour", "about", "roll", "coin", "formula", "open_dice", "players", "big"}
        for k, x in a.items(): x.setEnabled(bool(can.get(k, True)) and (not air or k in free))
        a["veil"].setEnabled(here != e.map.root.id)
        a["curtain"].setEnabled(bool(p))
        note = self.note.sheet
        for k, back, name in (("undo", True, e.undo_name), ("redo", False, e.redo_name)):
            d = note and note.document()
            strokes = (c.field_undo if back else c.field_redo) or bool(d and (d.isUndoAvailable() if back else d.isRedoAvailable()))
            t = "Annuler" if back else "Rétablir"
            a[k].setText(f"{t} la frappe" if strokes else f"{t} : {name}" if name else t)
            a[k].setEnabled(not air and bool(strokes or name))
        v = e.map.veiled(here)
        a["veil"].setText("Dévoiler" if v else "Voiler")
        a["fold"].setText(("Déplier" if i.folded else "Replier") + " la branche (Espace)")
        a["isolate"].setText("Revenir à toute la carte" if c.focus else "Isoler la branche")
        a["play"].setText("Arrêter le son" if pl.playing and pl.idea == i.id else "Écouter le son (Maj+Espace)")
        on = {"veil": v, "lamp": i.lamp, "done": i.done, "note": prefs.on("note"), "filter": self.filtering, "styles": prefs.on("styles"), "patch": c.patching, "deck": prefs.on("mj"), "players": p, "big": p and p.shown == here,
              "curtain": p and p.curtain, "open_dice": self.open_dice, "conductor": air, "loose": c.loose, "sides": e.map.two_sided, "extras": prefs.on("touches"), "night": c.night, "full": self.isFullScreen(),
              "arrow_both": w and w.both}
        for k, x in on.items(): a[k].setChecked(bool(x))
        for k in (None, *SIGNALS):
            a[f"signal:{k or ''}"].setChecked(c.signal == k)
            a[f"cable:{k or ''}"].setChecked(bool(w) and w.kind == k)

    # disposition et affichage

    @property
    def conducting(self): return bool(self.conductor) and not self.conductor.isHidden()
    @property
    def here(self): return self.conductor.step.idea.id if self.conducting else self.editor.selection
    def home(self): return os.path.dirname(self.path) if self.path else None

    def arrange(self):
        w, h, top, air = self.board.width(), self.board.height(), Header.HEIGHT, self.conducting
        note, tools, deck = prefs.on("note") and not air, prefs.on("styles") and not air, prefs.on("mj") and not air
        side, left, floor = NotePanel.WIDTH if note else 0, Toolbox.WIDTH + 10 if tools else 0, h - (Deck.HEIGHT if deck else 0)
        self.canvas.setGeometry(left, top, w - side - left, floor - top)
        self.header.setGeometry(0, 0, w, top)
        self.scroll.setGeometry(0, top, left, floor - top)
        self.note.setGeometry(w - side, top, side, floor - top)
        self.deck.setGeometry(0, floor, w, Deck.HEIGHT)
        for x, v in ((self.canvas, not air), (self.header, not air), (self.scroll, tools), (self.note, note), (self.deck, deck)): x.setVisible(v)
        if self.conductor: self.conductor.setGeometry(0, 0, w, h)
        s = Tray.SIZE
        if air: self.tray.move(w - s.width() - 16, h - s.height() - 120)
        else: self.tray.move(left + 16, floor - s.height() - 16)

    def _finish(self): self.canvas.commit(); self.note.commit()
    def settle(self):
        """Une phrase en cours d'écriture fait partie de la carte : on la range avant d'agir."""
        if prefs.on("note"): self.note.commit_link()
        self.editor.finish_typing()
    def settled(self): self.settle(); return self.editor.map

    def _changed(self):
        self.canvas.reload()
        self._selected()
        if self.conductor: self.conductor.reload()
        self.mirror()
        self._title()
        if self.editor.modified and not self.editor.typing: self.saver.start()
    def _selected(self): self.canvas.selection_changed(); self.refresh()

    def refresh(self):
        e, c = self.editor, self.canvas
        i, extras = e.current, prefs.on("touches")
        root = i.id == e.map.root.id
        self._remember(i.id)
        l = list(e.map.root.all())
        states = [s for s in map(vault.state, (x for x in l if x.canon)) if s]
        self.counts = len(l), sum(x.done for x in l), len(states), sum(s.off for s in states)
        if self.veil_key.isHidden() == extras:
            for k in self.extra_keys: k.setVisible(extras)
        self.patch_key.lit, self.free_key.lit, self.lamp_key.lit, self.done_key.lit, self.fold_key.lit = c.patching, c.loose, i.lamp, i.done, i.folded
        self.veil_key.lit = e.map.veiled(i.id)
        self.veil_key.setEnabled(not root)
        self.fold_key.setEnabled(not root and bool(i.children))
        self.sides_key.lit, self.note_key.lit, self.night_key.lit, self.style_key.lit = e.map.two_sided, prefs.on("note"), c.night, prefs.on("styles")
        self.show_deck()
        self.note.refresh()
        if prefs.on("styles"): self.toolbox.rebuild()
        self.numbers()
        self.header.arrange()
        if self.header.search.text(): self.find_hits()
        self.states()
    def numbers(self):
        if not hasattr(self, "counts"): return
        n, (ideas, done, linked, off) = len(self.editor.chosen), self.counts
        self.header.screen.cells = [("CHOISIES", str(n)) if n > 1 else ("IDÉES", str(ideas)), ("FAITES", str(done)), ("ZOOM", f"{round(self.canvas.scale * 100)}%")] + (
            [("CANON", "—" if not vault.library else f"≠ {off}" if off else "OK")] if linked else [])

    def _panel(self, key):
        self.settle()
        prefs.flip(key)
        self.arrange()
        self.refresh()
        self.canvas.setFocus()
        return prefs.on(key)
    def toggle_note(self):
        if self._panel("note"): self.note.pages[0].setFocus()
    def toggle_styles(self):
        if not self._panel("styles"): self.toolbox.whole = False
    def toggle_deck(self): self._panel("mj")
    def toggle_extras(self):
        prefs.flip("touches")
        for w in self.app.windows: w.refresh()
    def toggle_night(self): prefs.flip("nuit"); self.canvas.night = prefs.on("nuit"); self.refresh(); self.mirror()
    def full(self): self.showNormal() if self.isFullScreen() else self.showFullScreen()

    # édition

    def edit(self, name):
        """Couper, copier, coller, tout choisir : dans le champ qui a le clavier, sinon sur la carte."""
        f = QApplication.focusWidget()
        if isinstance(f, (QTextEdit, QLineEdit)): getattr(f, name)()
        else: getattr(self.canvas, {"selectAll": "select_all"}.get(name, name))()
    def undo(self, back):
        f = QApplication.focusWidget()
        if isinstance(f, QLineEdit) and (f.isUndoAvailable() if back else f.isRedoAvailable()): f.undo() if back else f.redo()
        elif self.note.undo(back): pass
        elif self.canvas.field: self.canvas.undo() if back else self.canvas.redo()
        else: self.editor.undo() if back else self.editor.redo()

    def flip(self, name, key):
        """Bascule toutes les idées choisies ensemble : si une seule est éteinte, on les allume toutes."""
        on = not all(getattr(self.editor.map.find(i), key) for i in self.editor.chosen)
        self.editor.all(name, lambda i: setattr(i, key, on))
    def clear(self, name, key, value=None): self.editor.all(name, lambda i: setattr(i, key, value))
    def toggle_lamp(self): self.flip("Voyant", "lamp")
    def toggle_done(self): self.flip("Fait", "done")
    def toggle_fold(self): self.canvas.toggle_fold(self.editor.selection)
    def toggle_sides(self): self.editor.perform("Disposition", lambda m: setattr(m, "two_sided", not m.two_sided)); self.canvas.fit()
    def link_ideas(self): self.canvas.setFocus(); self.canvas.start_link()
    def summarize(self): self.settle(); self.canvas.summarize()
    def drop_brace(self): self.editor.all("Défaire l'accolade", lambda i: setattr(i, "gathers", []))
    def remove_image(self): self.clear("Retirer l'image", "picture")
    def _clip(self, s): QApplication.clipboard().setText(s)

    def toggle_loose(self): self.settle(); self.canvas.loose = not self.canvas.loose; self.refresh(); self.canvas.setFocus()
    def put_back(self): self.clear("Remettre en place", "spot")
    def put_all_back(self):
        def go(m):
            for i in m.root.all(): i.spot = None
        self.editor.perform("Tout remettre en place", go)
        self.canvas.fit()

    @property
    def tops(self): return [i.id for i in self.editor.map.tops(self.editor.chosen)]
    def shift(self, d):
        ids = self.editor.map.grouped(self.tops)
        def go(m):
            for i in ids if d < 0 else ids[::-1]:
                if not m.shift(i, d): break
        self.editor.perform("Monter" if d < 0 else "Descendre", go)
    def toward(self, x):
        id = self.editor.selection
        n = self.canvas.layout_.get(id)
        if n and n.depth > 0: self.editor.perform("Déplacer la branche", lambda m: m.demote(id) if n.side == x else m.promote(id))
    def duplicate(self):
        m = self.editor.map
        l = m.tops(self.editor.chosen)
        p = m.parent(l[-1].id) if l else None
        if not p: return
        k, c = next(k for k, i in enumerate(p.children) if i.id == l[-1].id), m.clip(l).fresh()
        self.editor.perform("Dupliquer", lambda m: m.paste(c, p.id, k + 1, l[-1].side), c.ideas[0].id)
    def levels(self, n): self.editor.perform("Niveaux visibles", lambda m: m.unfold(n or 10000)); self.canvas.fit()
    def sort(self): id = self.editor.selection; self.editor.perform("Trier", lambda m: m.find(id).sort_children())
    def split(self):
        """Chaque ligne du texte devient une idée ; la première garde la branche."""
        i = self.editor.current
        p, l = self.editor.map.parent(i.id), [x.strip() for x in lines(i.text) if x.strip()]
        if not p or len(l) < 2: beep(); return
        k = next(k for k, x in enumerate(p.children) if x.id == i.id)
        def go(m):
            m.find(i.id).text = l[0]
            for n, x in enumerate(l[1:]): m.insert(Idea(x), p.id, k + 1 + n, i.side)
        self.editor.perform("Scinder", go)
    def join(self):
        """Les idées choisies se fondent dans la première, enfants compris."""
        l = self.editor.map.tops(self.editor.chosen)
        if len(l) < 2: beep(); return
        first = l[0].id
        def go(m):
            for x in l[1:]:
                i, t = m.root.remove(x.id), m.find(first)
                t.text += "\n" + i.text
                if i.note: t.note += ("\n\n" if t.note else "") + i.note
                if i.detail: t.detail += ("\n" if t.detail else "") + i.detail
                t.attributes += i.attributes
                t.icons += [k for k in i.icons if k not in t.icons]
                t.link = t.link or i.link
                for k in ("picture", "canon", "sound", "seconds"):
                    if getattr(t, k) is None: setattr(t, k, getattr(i, k))
                t.children += i.children
                # Les flèches de l'idée absorbée suivent.
                for a in m.arrows: a.frm, a.to = first if a.frm == i.id else a.frm, first if a.to == i.id else a.to
        self.editor.perform("Fusionner", go, first)
    def branch_to_map(self):
        self.settle()
        c = self.editor.map.clip([self.editor.current]).fresh()
        c.ideas[0].side = None
        self.app.add(MindMap(c.ideas[0], c.arrows, c.images, c.styles, list(self.editor.map.levels)), changed=True)

    def set_time(self):
        self.settle()
        now = self.editor.current.seconds
        s = dialogs.ask(self, "Durée prévue", "3 = trois minutes. Aussi : 3:20, 90s, 1h15. Vide pour l'enlever. Sur un parent, elle vaut pour toute la branche.", clock(now) if now is not None else "")
        if s is None: return
        v = parse(s)
        if v is None and s not in ("", "0"): beep(); return
        self.clear("Changer la durée", "seconds", v)

    # fichiers joints

    def _pick(self, title, kinds, many=True):
        d = prefs.get("dossier") or QStandardPaths.writableLocation(QStandardPaths.StandardLocation.HomeLocation)
        l = QFileDialog.getOpenFileNames(self, title, d, kinds)[0] if many else [QFileDialog.getOpenFileName(self, title, d, kinds)[0]]
        if l and l[0]: prefs.set("dossier", os.path.dirname(l[0])); return l
        return []
    AUDIO = "Sons (" + " ".join("*" + x for x in sorted(sound.MORE)) + ");;Tous les fichiers (*)"
    def insert_image(self):
        self.settle()
        l = self._pick("Ajouter une image", "Images (*.png *.jpg *.jpeg *.gif *.webp *.svg *.bmp *.tif *.tiff *.heic *.avif);;Tous les fichiers (*)")
        if l: self.canvas.insert_files(l)
    def insert_sound(self):
        self.settle()
        l = self._pick("Ajouter un son", self.AUDIO)
        if l: self.canvas.insert_files(l)
    def remove_sound(self):
        if sound.player.idea in self.editor.chosen: sound.player.stop()
        self.clear("Retirer le son", "sound")
    def find_sound(self, id):
        """Le fichier n'est plus là : on propose de montrer où il est passé."""
        s = self.editor.map.find(id).sound
        if not dialogs.choose(self, f"« {s.name} » est introuvable", f"Il était ici :\n{s.path}", ["Annuler", "Retrouver…"]): return
        l = self._pick("Retrouver " + s.name, self.AUDIO, False)
        new = l and sound.load(l[0])
        if new: self.editor.set("Retrouver le son", id, sound=new)
        elif l: beep()
    def _broken(self, name):
        if self.isActiveWindow(): self.canvas.say(f"« {name} » ne se laisse pas lire")

    # flèche choisie

    def arrow_set(self, name, **k):
        id = self.canvas.arrow
        if id: self.editor.perform(name, lambda m: m.arrow(id).__dict__.update(k))
    def label_arrow(self):
        a = self.editor.map.arrow(self.canvas.arrow)
        s = dialogs.ask(self, "Texte de la flèche", "", a.label) if a else None
        if s is not None: self.arrow_set("Texte de la flèche", label=s)
    def reverse_arrow(self): a = self.editor.map.arrow(self.canvas.arrow); self.arrow_set("Inverser la flèche", frm=a.to, to=a.frm)
    def both_arrow(self): self.arrow_set("Double sens", both=not self.editor.map.arrow(self.canvas.arrow).both)
    def cable_kind(self, k): self.arrow_set("Changer de câble", kind=k, **({} if k else {"plug": None, "socket": None}))

    # patch

    def toggle_patch(self): self.settle(); self.canvas.patching = not self.canvas.patching; self.refresh(); self.canvas.setFocus()
    def set_signal(self, k): self.canvas.signal = k; self.canvas.update()
    def add_module(self, mod):
        self.settle()
        i, into = Idea(mod[0]), self.editor.selection
        patch.set_jacks(i, mod[1], mod[2])
        self.editor.perform("Ajouter un module", lambda m: m.insert(i, into), i.id)
    def edit_jacks(self):
        self.settle()
        now = patch.jacks(self.editor.current)
        l = dialogs.ask_many(self, "Prises du module", "Les entrées, puis les sorties, séparées par des virgules.",
                             [(", ".join(j.name for j in now if not j.out), "Entrées : IN, CUTOFF CV"), (", ".join(j.name for j in now if j.out), "Sorties : OUT")])
        if l: self.editor.all("Changer les prises", lambda i: patch.set_jacks(i, *l))
    def patch_sheet(self):
        s = patch.sheet(self.settled())
        if not s: dialogs.tell(self, "Aucun câble", "En mode patch (Ctrl+Alt+C), tire un câble d'une prise à une autre.")
        elif dialogs.choose(self, "Feuille de patch", "De quoi rebrancher de zéro.", ["Fermer", "Copier"], s): self._clip(s)

    # canon

    def with_library(self, go):
        """Le dossier des fiches, demandé la première fois."""
        self.settle()
        if vault.library and vault.library.cards: go(vault.library)
        else: self.choose_vault(lambda: go(vault.library))
    def choose_vault(self, then=lambda: None):
        d = QFileDialog.getExistingDirectory(self, "Le dossier de tes fiches Markdown. Ramure les lit, sans jamais les modifier.", vault.root or os.path.expanduser("~"))
        if not d: return
        vault.choose(d)
        def ready():
            if vault.library and vault.library.cards: then()
            else: dialogs.tell(self, "Aucune fiche ici", "Ce dossier ne contient pas de fichier Markdown lisible.")
        vault.reload(ready)
    def link_canon(self):
        id = self.editor.selection
        def go(l):
            i = self.editor.map.find(id)
            if not i: return
            c = l.card(i.canon) if i.canon else None
            c = dialogs.pick_card(self, l, c.name if c else lines(i.text)[0], flat(i.text))
            if c: self.editor.set("Lier au canon", id, canon=c.link)
        self.with_library(go)
    def match_canon(self):
        """Lie d'un coup les idées de la branche dont le texte est exactement le nom ou l'alias d'une seule fiche."""
        top = self.editor.selection
        def go(l):
            n = 0
            def tie(m):
                nonlocal n
                for i in m.find(top).all():
                    c = None if i.canon else l.named(i.text)
                    if c: i.canon = c.link; n += 1
            self.editor.perform("Reconnaître le canon", tie)
            dialogs.tell(self, f"{n} idée{'s liées' if n > 1 else ' liée'} au canon" if n else "Aucune idée reconnue", "Seules les idées qui portent exactement le nom d'une fiche, ou l'un de ses alias, sont liées.")
        self.with_library(go)
    def unlink_canon(self): self.clear("Délier du canon", "canon")

    def show_card(self, id):
        """Ce que dit la fiche, et ce qui diverge."""
        self.settle()
        i = self.editor.map.find(id)
        if not i or not i.canon: return
        if not vault.library: self.with_library(lambda _: self.show_card(id)); return
        l, s = vault.library, vault.library.state(i)
        c = l.card(i.canon)
        moved, out = bool(c) and c.mark != i.canon.mark, []
        def put(t, color="#F3EEE3", bold=False): out.append(f'<div style="color:{color};{"font-weight:bold;" if bold else ""}white-space:pre-wrap">{dialogs._safe(t) or "&nbsp;"}</div>')
        if c:
            put("  ·  ".join(x for x in (c.kind, c.status, c.path) if x), "#9A9284")
            if c.definition: put(c.definition)
        says = {"ok": "Conforme : la fiche n'a pas bougé depuis ta dernière lecture.", "draft": f"La fiche n'est pas canonique : statut « {s.what} ».", "changed": "La fiche a changé depuis ta dernière lecture.",
                "clash": "Cette idée contredit la fiche. Le canon tranche.", "missing": f"Elle n'est plus dans le dossier du canon :\n{i.canon.path}"}[s.kind]
        if s.kind == "clash":
            put("")
            for k in s.what: put("≠ " + k, "#E5533D", True)
        if moved:
            d = Library.difference(i.canon, c)
            put("")
            if d is None: put("Ramure n'a pas gardé l'ancien texte : relis la fiche.")
            else:
                put("Ce qui a changé", bold=True)
                for gone, t in d: put(("− " if gone else "+ ") + t, "#E5533D" if gone else "#7FB069")
        acts = [("Fermer", None)]
        if c:
            if moved: acts.append(("J'ai relu", lambda: self.editor.set("Relire la fiche", id, canon=c.link)))
            acts.append(("Ouvrir la fiche", lambda: QDesktopServices.openUrl(QUrl.fromLocalFile(c.file))))
        else: acts.append(("Lier à une autre…", lambda: (self.canvas.go(id), self.link_canon())))
        k = dialogs.choose(self, c.name if c else "Fiche introuvable", says, [t for t, _ in acts], "".join(out) or None, tall=280 if moved else 110)
        if acts[k][1]: acts[k][1]()

    # jeu de rôle

    def mirror(self):
        # Les joueurs ne voient jamais une phrase en cours d'écriture : on attend qu'elle soit finie, et peut-être voilée.
        if self.players and not self.editor.typing: self.players.follow(self.editor.map, self.canvas.night)
    def title(self, id): i = self.editor.map.find(id); return flat(i.text) if i else ""

    def toggle_veil(self):
        self.settle()
        m, ids = self.editor.map, [self.here] if self.conducting else self.tops
        if not ids or ids == [m.root.id]: beep(); return
        shown = all(m.veiled(i) for i in ids)
        def go(m):
            for i in ids:
                if shown: m.unveil(i)
                else: m.find(i).secret = True
        self.editor.perform("Dévoiler" if shown else "Voiler", go)
        if shown: self.log("Dévoilé : " + ", ".join(map(self.title, ids)))

    def roll_dice(self):
        self.settle()
        m = self.editor.map
        t = Throw.of(m.find(self.here)) if self.conducting or len(self.editor.chosen) < 2 else Throw.among([m.find(i) for i in self.editor.chosen])
        if t: self.cast(t)
        else: beep(); self.tray.say("Tout est déjà sorti (Ctrl+K remet une idée en jeu)")
    def cast(self, t):
        """Lance pour de bon : la piste, la carte, le journal, et les joueurs si les dés sont publics."""
        if self.tray.rolling: return
        name = self.title(t.target) if t.target else ""
        def done():
            self.log(t.line(name))
            if t.target and self.editor.map.find(t.target): self.conductor.go_to(t.target) if self.conducting else self.canvas.go(t.target)
        self.tray.roll(t, name, done)
        # Devant les joueurs, le nom d'une idée voilée reste caché ; seul le résultat se voit.
        if self.open_dice and self.players: self.players.roll(t, name if t.target and not self.editor.map.veiled(t.target) else "")
    def flip_coin(self):
        """Pile ou face entre deux idées choisies, ou entre les deux enfants encore en jeu ; sinon une simple pièce."""
        self.settle()
        m = self.editor.map
        two = [m.find(i) for i in self.editor.chosen] if not self.conducting and len(self.editor.chosen) == 2 else [k for k in m.find(self.here).children if not k.done and not k.gathers]
        self.cast(Throw.flip(two if len(two) == 2 else ()))
    def roll_formula(self):
        self.settle()
        s = dialogs.ask(self, "Lancer des dés", "Un nombre de dés, leurs faces, un bonus : 2d6+3, d20, d%.", "2d6")
        if s is None: return
        d = Dice.find(s)
        self.cast(Throw.free(d)) if d else beep()

    def log(self, s): self.journal.add(s); self.show_deck()
    def show_deck(self):
        m, p = self.editor.map, self.players
        if self.fight:
            self.fight.keep(lambda i: bool(m.find(i)))
            if not self.fight.order: self.fight = None
        d = self.deck
        self.deck_key.lit, d.open.lit, d.screen.lit = prefs.on("mj"), self.open_dice, bool(p)
        d.big.lit, d.curtain.lit = bool(p) and p.shown == self.editor.selection, bool(p) and p.curtain
        d.curtain.setEnabled(bool(p))
        d.show_game(self.fight, m, self.journal)
    def toggle_open_dice(self): self.open_dice = not self.open_dice; self.refresh()
    def toggle_curtain(self):
        if not self.players: beep(); return
        self.players.curtain = not self.players.curtain
        self.refresh()

    def enter_combat(self):
        """Les idées choisies, ou les enfants de celle-ci, entrent en combat ; celles qui y sont déjà n'en bougent pas."""
        self.settle()
        m, i, f = self.editor.map, self.editor.current, self.fight or Combat()
        before = len(f.order)
        f.enter([m.find(k) for k in self.editor.chosen] if len(self.editor.chosen) > 1 else [k for k in i.children if not k.done] if i.children else [i])
        if not len(f.order) > max(before, 1): beep(); self.tray.say("Un combat se joue au moins à deux"); return
        self.fight = f
        self.log(f"{len(f.order) - before} de plus au combat" if before else "Combat : " + ", ".join(f"{self.title(x.id)} {x.score}" for x in f.order))
        self.states()
    def next_turn(self):
        f = self.fight
        if not f: beep(); return
        r, m = f.round, self.editor.map
        if not f.next(lambda i: bool(m.find(i)) and not Combat.down(m.find(i))): beep(); self.tray.say("Plus personne n'est debout"); return
        self.log(f"Tour {f.round}") if f.round != r else self.show_deck()
        self.canvas.go(f.now)
    def end_combat(self):
        f, self.fight = self.fight, None
        if f: self.log(f"Fin du combat, tour {f.round}"); self.states()
    def ask_score(self, id):
        self.settle()
        now = next((f.score for f in self.fight.order if f.id == id), "") if self.fight else ""
        s = dialogs.ask(self, f"Initiative de « {self.title(id)} »", "Le résultat annoncé à la table.", str(now))
        if s is None or not self.fight: return
        try: self.fight.set(id, int(s.replace("−", "-")))
        except ValueError: beep()
        self.show_deck()
    def ask_life(self, id):
        self.settle()
        i = self.editor.map.find(id)
        k = Combat.life(i) if i else None
        if k is None: return
        a = i.attributes[k]
        s = dialogs.ask(self, f"{a.name} de « {self.title(id)} » : {a.value}", "-5 en retire cinq, +3 en rend trois, 8 fixe à huit.", "-")
        if s is None: return
        v = Gauge.read(a.value).told(s)
        if not v: beep(); return
        def go(m): l = m.find(id).attributes; l[k] = a.__class__(a.name, v)
        self.editor.perform("Jauge", go)
        self.log(f"{self.title(id)} : {a.name} {v}")
    def add_gauge(self):
        self.settle()
        s = dialogs.ask(self, "Ajouter une jauge", "Un nom et deux nombres. Un clic à droite de la jauge monte d'un cran, à gauche descend. Une étoile devant le nom (*PV) la cache aux joueurs.", "PV : 10/10")
        if s is None: return
        l = attributes(s)
        if not l or not Gauge.read(l[0].value): beep(); return
        self.editor.all("Ajouter une jauge", lambda i: i.attributes.append(l[0]))
    def keep_journal(self):
        """Le journal devient la note d'une idée voilée, sous le centre."""
        self.settle()
        if not self.journal.lines: beep(); return
        t = datetime.now()
        month = "janvier février mars avril mai juin juillet août septembre octobre novembre décembre".split()[t.month - 1]
        i = Idea(f"Journal du {t.day} {month}, {t:%H:%M}", note=self.journal.text, secret=True)
        self.journal = Journal()
        self.editor.perform("Ranger le journal", lambda m: m.insert(i, m.root.id))

    def toggle_players(self):
        self.settle()
        self.players.close() if self.players else self.open_players()
    def open_players(self):
        if self.players: return self.players
        p = self.players = Players(self)
        def closed(): self.players = None; self.refresh()
        p.closed = closed
        p.follow(self.editor.map, self.canvas.night)
        p.show()
        self.refresh()
        return p
    def show_big(self):
        self.settle()
        id, p = self.here, self.players
        if p and p.shown == id and not p.curtain: p.show_idea(None); self.refresh(); return
        if self.editor.map.veiled(id):
            if not dialogs.choose(self, "Cette idée est voilée", "Pour la montrer aux joueurs, il faut la dévoiler, avec sa branche et les idées qui y mènent.", ["Annuler", "Dévoiler et montrer"]): return
            self.editor.perform("Dévoiler", lambda m: m.unveil(id))
        p = self.open_players()
        p.curtain = False
        p.show_idea(id)
        self.log("Montré : " + self.title(id))
        self.states()

    # récit et antenne

    def tell_story(self):
        """La carte racontée en plein écran ; si une branche est isolée, elle seule."""
        if self.teller: return
        self.settle()
        f = self.canvas.focus
        # Une branche voilée ne se raconte pas : on prend alors toute la carte.
        m = self.editor.map if f and self.editor.map.veiled(f) else self.canvas.shown_map()
        t = self.teller = Teller(Story(m, self.canvas.night))
        def closed(): self.teller = None; self.activateWindow()
        t.closed = closed
        t.open(self.screen())

    def toggle_conductor(self):
        c = self.conductor
        if self.conducting:
            c.hide()
            self.arrange()
            self.air_key.lit = c.busy
            if self.canvas.layout_.get(c.step.idea.id): self.editor.select(c.step.idea.id)
            self.refresh()
            self.canvas.setFocus()
            return
        self.settle()
        if not c:
            c = self.conductor = Conductor(self.editor)
            c.home, c.lost, c.leave = self.home, self.find_sound, self.toggle_conductor
            c.game = lambda k: {"d": self.roll_dice, "p": self.flip_coin, "n": self.toggle_curtain, "v": self.toggle_veil, "m": self.show_big}[k]()
            c.setParent(self.board)
        c.show()
        self.tray.raise_()
        self.arrange()
        c.open(self.canvas.focus, self.editor.selection)
        self.refresh()
        c.setFocus()

    # recherche

    def start_search(self): self.header.search.setFocus(); self.header.search.selectAll()
    def toggle_filter(self):
        """Vrai : ce qui ne répond pas disparaît. Faux : il est seulement estompé."""
        self.filtering = not self.filtering
        self.find_hits()
        self.states()
        if self.filtering and not self.header.search.text(): self.start_search()
    def add_token(self, t): f = self.header.search; f.setText((f.text() + " " + t).strip()); f.setFocus()
    def find_hits(self):
        q, c, root = self.header.search.text().strip(), self.canvas, self.editor.map.root
        if not q: self.found, self.asked, c.hits, c.filter = [], "", None, None; return
        self.found = self._match(q)
        if q != self.asked: self.asked, self.at = q, -1
        if self.filtering: c.hits, c.filter = None, set(self.found); return
        c.filter = None
        # Une branche repliée qui contient une réponse reste allumée.
        show = set(self.found)
        for id in self.found:
            shut = next((p for p in root.path(id) if self.editor.map.find(p).folded), None)
            if shut: show.add(shut)
        c.hits = show
    def _match(self, q): f = matcher(q); return [i.id for i in self.editor.map.root.all() if f(i)]
    def next_hit(self):
        if not self.found: beep(); return
        self.at = (self.at + 1) % len(self.found)
        self.canvas.go(self.found[self.at])
    def clear_search(self):
        if self.header.search.text(): self.header.search.clear()
    def replace_text(self):
        self.settle()
        l = dialogs.ask_many(self, "Remplacer dans toute la carte", "Textes, détails et notes. Une seule étape à annuler.", [(self.header.search.text(), "Chercher"), ("", "Remplacer par")], "Remplacer")
        if not l or not l[0]: return
        find = re.compile(re.escape(l[0]), re.I)
        def go(m):
            for i in m.root.all():
                for k in ("text", "detail", "note"): setattr(i, k, find.sub(lambda _: l[1], getattr(i, k)))
        self.editor.perform("Remplacer", go)

    # retour sur ses pas

    def _remember(self, id):
        if self.editor.typing or (0 <= self.place < len(self.trail) and self.trail[self.place] == id): return
        self.trail = self.trail[:self.place + 1][-200:] + [id]
        self.place = len(self.trail) - 1
    def travel(self, d):
        k = self.place + d
        while 0 <= k < len(self.trail) and not self.editor.map.find(self.trail[k]): k += d
        if not 0 <= k < len(self.trail): beep(); return
        self.place = k
        self.canvas.go(self.trail[k])

    # le fichier

    @property
    def name(self):
        if self.path: return os.path.splitext(os.path.basename(self.path))[0]
        t = models.clean(self.editor.map.root.text)
        return "Carte" if not t or t == "Idée centrale" else t
    def _title(self):
        self.setWindowTitle(f"{self.name}[*] — Ramure")
        self.setWindowModified(self.editor.modified)
    def _at(self, path):
        self.path, self.stuck = os.path.realpath(path), False
        self.stamp = self._stamp()
        self._title()
    def _stamp(self):
        try: s = os.stat(self.path); return s.st_mtime_ns, s.st_size
        except OSError: return None

    def _write(self, path):
        models.write_file(path, sound.waves.filled(self.editor.map).dump())
        self._at(path)
        self.editor.saved()
        self.app.drop_draft(self.draft)
        self._title()

    def autosave(self):
        """Comme sur Mac : le fichier suit la carte. Une carte sans fichier garde un brouillon, repris si l'app s'arrête mal."""
        if not self.editor.modified: self.app.drop_draft(self.draft); return
        if self.editor.typing: self.saver.start(); return
        if self.path and not self.stuck:
            if self._stamp() == self.stamp:
                try: self._write(self.path); return
                except Failure as e: self.stuck = True; self.canvas.say(str(e))
            else: self.stuck = True; self.canvas.say("Le fichier a changé ailleurs : Ctrl+S pour choisir")
        self.app.keep_draft(self.draft, self.editor.map)

    def save(self):
        self.settle()
        if not self.path: return self.save_as()
        if self._stamp() not in (self.stamp, None):
            k = dialogs.choose(self, f"« {self.name} » a changé ailleurs", "Un autre programme a modifié ce fichier depuis son ouverture. L'enregistrer ici effacerait ce changement.", ["Annuler", "Remplacer", "Enregistrer sous…"])
            if k != 1: return self.save_as() if k else False
        return self._try(lambda: self._write(self.path))
    def _try(self, f):
        try: f(); return True
        except (Failure, OSError) as e: dialogs.tell(self, "L'enregistrement a échoué", str(e)); return False
    def _where(self, title, ext, kind, name=None):
        d = self.home() or prefs.get("dossier") or QStandardPaths.writableLocation(QStandardPaths.StandardLocation.DocumentsLocation)
        f = QFileDialog(self, title, os.path.join(d, (name or self.name) + "." + ext), f"{kind} (*.{ext})")
        f.setAcceptMode(QFileDialog.AcceptMode.AcceptSave)
        f.setDefaultSuffix(ext)
        f.selectFile(f"{name or self.name}.{ext}")
        if f.exec() != QDialog.DialogCode.Accepted or not f.selectedFiles(): return None
        p = f.selectedFiles()[0]
        if not p.lower().endswith("." + ext):
            p += "." + ext
            if os.path.exists(p) and not dialogs.choose(self, f"Remplacer « {os.path.basename(p)} » ?", "Un fichier porte déjà ce nom.", ["Annuler", "Remplacer"]): return None
        prefs.set("dossier", os.path.dirname(p))
        return p
    def save_as(self):
        self.settle()
        p = self._where("Enregistrer la carte", "ramure", "Carte Ramure")
        if not p: return False
        ok = self._try(lambda: self._write(p))
        if ok: self.app.note_recent(self.path)
        return ok
    def revert(self):
        self.settle()
        m = self.opened
        self.editor.perform("Revenir à la version d'ouverture", lambda x: x.__dict__.update(m.copy().__dict__), m.root.id)
        self.canvas.fit()

    def save_model(self):
        self.settle()
        s = dialogs.ask(self, "Enregistrer comme modèle", "Il apparaîtra dans Fichier → Nouvelle carte d'après un modèle… Cette carte-ci n'en dépend pas.", models.clean(self.editor.map.root.text) or "")
        if s is None: return
        n = models.clean(s)
        if not n: beep(); return
        if models.path(n).exists() and not dialogs.choose(self, f"Remplacer le modèle « {n} » ?", "L'ancien sera perdu.", ["Annuler", "Remplacer"]): return
        self._try(lambda: models.save(self.editor.map, n))

    def export(self, ext):
        m, n = self.settled(), self.editor.map.secrets
        if n:
            # Une carte à secrets sort d'office en version joueurs.
            k = dialogs.choose(self, f"{n} idée{'s voilées' if n > 1 else ' voilée'}", "La version joueurs sort sans les idées voilées, les notes ni les sons.", ["Annuler", "Tout exporter", "Version joueurs"])
            if not k: return
            if k == 2: m = m.for_players()
        p = self._where("Exporter", ext, dict(export.KINDS)[ext])
        if not p: return
        if ext != "gif": self._try(lambda: export.write(m, ext, self.canvas.night, p)); return
        from .grow import Grow, GrowSheet
        def go():
            s = GrowSheet(self, Grow(m, self.canvas.night, p))
            s.exec()
            if s.error: raise s.error
        self._try(go)

    def print_map(self):
        """La carte entière sur une page, couchée si elle est plus large que haute."""
        from PyQt6.QtPrintSupport import QPrintDialog, QPrinter
        m = self.settled()
        r = export.Renderer.of(m.for_players() if m.secrets else m)
        t = QPrinter(QPrinter.PrinterMode.HighResolution)
        t.setDocName(self.name)
        t.setPageOrientation(QPageLayout.Orientation.Landscape if r.area.width() > r.area.height() else QPageLayout.Orientation.Portrait)
        t.setPageMargins(QMarginsF(9, 9, 9, 9), QPageLayout.Unit.Millimeter)
        if QPrintDialog(t, self).exec() != QDialog.DialogCode.Accepted: return
        p = QPainter()
        if not p.begin(t): beep(); return
        s = t.pageRect(QPrinter.Unit.DevicePixel)
        r.fit(p, R(0, 0, s.width(), s.height()))
        p.end()

    def changeEvent(self, e):
        if e.type() == QEvent.Type.ActivationChange:
            if self.isActiveWindow(): self.app.front(self)
            else: self.editor.finish_typing()
        super().changeEvent(e)

    def closeEvent(self, e):
        self.settle()
        if self.editor.modified:
            if self.path and self._stamp() == self.stamp: ok = self._try(lambda: self._write(self.path))
            else:
                self.activateWindow()
                k = dialogs.choose(self, f"Enregistrer « {self.name} » ?", "Sinon, ce que tu as écrit sera perdu.", ["Annuler", "Ne pas enregistrer", "Enregistrer…"])
                ok = k == 1 or (k == 2 and self.save())
            if not ok: e.ignore(); return
        if not self.isFullScreen() and not self.isMaximized(): prefs.set("fenetre", f"{self.width()}x{self.height()}")
        self.saver.stop()
        self.app.drop_draft(self.draft)
        if self.conductor: self.conductor.finish()
        self.tray.close()
        if self.players: self.players.closed = lambda: None; self.players.close()
        if sound.player.idea and self.editor.map.find(sound.player.idea): sound.player.stop()
        self.app.forget(self)
        super().closeEvent(e)
