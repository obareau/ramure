"""Boîte à styles : pots d'encre, formes, lettres et tampons. Un clic habille toutes les idées choisies."""
from collections import namedtuple

from PyQt6.QtCore import QPointF as P, QRectF as R, Qt
from PyQt6.QtGui import QPainter, QPen
from PyQt6.QtWidgets import QAbstractButton, QColorDialog, QWidget

from . import dialogs, render, stamps
from .layout import Placed
from .model import Idea, Look, MindMap, NamedStyle
from .panels import HINTS
from .theme import ACCENT, BRANCHES, CREAM, DARK, INKS, PANEL, WHITE, alpha, centered, css, disc, inset, poly, rgb, rounded, write

TARGETS = [("ink", "TEXTE", "Couleur du texte"), ("fill", "FOND", "Couleur du fond"), ("edge", "CÂBLE", "Couleur du câble"), ("cloud", "NUAGE", "Nuage")]
SHAPES = [(None, "Selon le niveau"), ("bare", "Texte nu"), ("card", "Carte"), ("rect", "Rectangle"), ("capsule", "Capsule"), ("hexagon", "Hexagone")]
Cell = namedtuple("Cell", "rect help on act menu draw")


class Cap(QAbstractButton):
    """Une case de la boîte. Un vrai bouton, pour les lecteurs d'écran."""
    def __init__(self, parent, c):
        super().__init__(parent)
        self.c = c
        self.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self.show_cell(c)
        self.clicked.connect(lambda: self.c.act())
    def show_cell(self, c):
        self.c = c
        self.setGeometry(c.rect.toAlignedRect())
        self.setToolTip(c.help)
        self.setAccessibleName(c.help + (", choisi" if c.on else ""))
        self.update()
    def contextMenuEvent(self, _):
        if self.c.menu: self.c.menu()
    def paintEvent(self, _):
        p, c = QPainter(self), self.c
        p.setRenderHints(HINTS)
        p.translate(-P(self.pos()))
        q = rounded(inset(c.rect, 0.5), 4)
        p.fillPath(q, ACCENT if c.on else rgb(0x141311 if self.isDown() else 0x292724))
        p.strokePath(q, QPen(alpha(WHITE, 0.3 if c.on else 0.08), 1))
        c.draw(p, c.rect, DARK if c.on else CREAM)


def words(s, size=10.0): return lambda p, r, ink: centered(p, s, r.center(), size, ink, True)

def pot(p, r, c):
    """Un godet d'encre, avec son reflet."""
    d, m = min(r.width(), r.height()) - 8, r.center()
    disc(p, m, d / 2 + 2, rgb(0x080808))
    disc(p, m, d / 2, c)
    p.setPen(Qt.PenStyle.NoPen)
    p.setBrush(alpha(WHITE, 0.35))
    p.drawEllipse(R(m.x() - d * 0.28, m.y() - d * 0.35, d * 0.3, d * 0.2))


class Toolbox(QWidget):
    WIDTH = 236
    def __init__(self, editor):
        super().__init__()
        self.editor, self._whole, self.target, self.titles, self.caps = editor, False, "ink", [], []
        self.setAccessibleName("Boîte à styles")
        self.resize(self.WIDTH, 700)

    @property
    def whole(self): return self._whole
    @whole.setter
    def whole(self, v):
        """Vrai : la boîte habille tout le niveau de l'idée choisie, pas elle seule."""
        self._whole = v
        if v and self.target == "cloud": self.target = "ink"
        self.rebuild()
    @property
    def depth(self): return max(0, len(self.editor.map.root.path(self.editor.selection) or [1]) - 1)
    @property
    def shown(self): return self.editor.map.level(self.depth) if self.whole else self.editor.map.look(self.editor.current, self.depth)

    # effets

    def dress(self, name, f):
        """Change l'habit des idées choisies, ou celui de leur niveau."""
        if self.whole:
            d = self.depth
            self.editor.perform(name + " du niveau", lambda m: m.set_level(d, f(m.level(d))))
        else:
            def go(i): i.look = f(i.look)
            self.editor.all(name, go)

    def spread(self):
        """L'habit de l'idée choisie devient celui de tout son niveau."""
        i, d = self.editor.current, self.depth
        l = self.editor.map.own(i)
        if l.empty: return
        def go(m):
            m.set_level(d, l.over(m.level(d)))
            t = m.find(i.id)
            t.look, t.style = Look(), None
        self.editor.perform("Donner cet habit au niveau", go)
    def align(self):
        """Toutes les idées du niveau rentrent dans le rang."""
        d = min(self.depth, 3)
        def go(m):
            for i, k in m.root.walk():
                if min(k, 3) == d: i.look, i.style = Look(), None
        self.editor.perform("Aligner sur le niveau", go)

    def paint(self, color):
        t, name = self.target, next(n for k, _, n in TARGETS if k == self.target)
        if t == "cloud": self.editor.all(name, lambda i: setattr(i, "cloud", color))
        else: self.dress(name, lambda l: l.set(**{t: color}))
    def other(self, now):
        c = QColorDialog.getColor(css(now) or ACCENT, self.window(), "Une autre couleur")
        if c.isValid(): self.paint(c.name().upper())

    def bigger(self, d):
        def turn(now, depth): return min(48, max(8, (now if now is not None else render.style(depth).size) + d))
        if self.whole:
            k = self.depth
            self.dress("Taille du texte", lambda l: l.set(size=turn(l.size, k)))
            return
        ids = set(self.editor.chosen)
        def go(m):
            for i, depth in list(m.root.walk()):
                if i.id in ids: i.look = i.look.set(size=turn(m.look(i, depth).size, depth))
        self.editor.perform("Taille du texte", go)
    def bold(self):
        now = self.shown.bold
        on = not (render.style(self.depth).bold if now is None else now)
        self.dress("Gras", lambda l: l.set(bold=on))
    def italic(self):
        on = self.shown.italic is not True
        self.dress("Italique", lambda l: l.set(italic=on))
    def clear(self):
        if self.whole: self.dress("Effacer l'habit", lambda l: Look()); return
        def go(i): i.look, i.style, i.cloud = Look(), None, None
        self.editor.all("Effacer la mise en forme", go)
    def rainbow(self):
        def go(m):
            for k, i in enumerate(m.root.children): i.look = i.look.set(edge=BRANCHES[k % len(BRANCHES)])
        self.editor.perform("Une couleur par branche", go)

    def stamp(self, name, on):
        # Un seul tampon de priorité et un seul d'avancement à la fois.
        def kin(n): return n == name or (name.startswith("full-") and n.startswith("full-")) or (name.endswith("%") and n.endswith("%"))
        def go(i): i.icons = [n for n in i.icons if not kin(n)] + ([] if on else [name])
        self.editor.all("Tampon", go)

    def new_style(self):
        l = self.editor.map.look(self.editor.current, self.depth)
        if l.empty: return
        n = dialogs.ask(self.window(), "Nommer ce style", "Il reprend l'habit de l'idée choisie. Un nom déjà pris met ce style à jour partout.", self.editor.current.style or "")
        if n: self.keep_style(n, l)
    def keep_style(self, n, l):
        ids = set(self.editor.chosen)
        def go(m):
            k = next((k for k, s in enumerate(m.styles) if s.name == n), None)
            if k is None: m.styles.append(NamedStyle(n, l))
            else: m.styles[k] = NamedStyle(n, l)
            for i in m.root.all():
                if i.id in ids: i.style, i.look = n, Look()
        self.editor.perform("Créer un style", go)
    def use_style(self, s):
        def go(i):
            if i.style == s.name: i.style = None
            else: i.style, i.look = s.name, Look()
        self.editor.all("Appliquer un style", go)
    def drop_style(self, s):
        # Les idées gardent leur allure : l'habit du style leur est donné en propre.
        def go(m):
            for i in m.root.all():
                if i.style == s.name: i.look, i.style = i.look.over(s.look), None
            m.styles = [x for x in m.styles if x.name != s.name]
        self.editor.perform("Retirer le style", go)

    # disposition

    def rebuild(self):
        cells, self.titles = [], []
        i, l, m, w, y = self.editor.current, self.shown, 14.0, self.WIDTH - 28.0, 14.0
        half, box = w / 2, w / 6
        def title(t):
            nonlocal y
            self.titles.append((t, y))
            y += 20
        def add(x, wide, high, help, on, act, draw, menu=None, dy=0): cells.append(Cell(R(m + x, y + dy, wide, high), help, on, act, menu, draw))

        here = min(self.depth, 3)
        name = MindMap.LEVELS[here]
        title("HABILLER")
        n = len(self.editor.chosen)
        add(0, half - 3, 26, "Habiller les idées choisies", not self.whole, lambda: setattr(self, "whole", False), words(f"{n} IDÉES" if n > 1 else "L'IDÉE", 9.5))
        def stairs(p, r, ink):
            # Quatre marches ; celle du niveau visé est pleine.
            for k in range(4): p.fillRect(R(r.x() + 8 + k * 5, r.y() + 6 + k * 4, 9, 2.5), ink if k == here else alpha(ink, 0.3))
            words(name.upper(), 9.5)(p, R(r.x() + 30, r.y(), r.width() - 32, r.height()), ink)
        add(half, half - 3, 26, f"Habiller tout le niveau : {name}", self.whole, lambda: setattr(self, "whole", True), stairs)
        y += 32
        if self.whole:
            add(0, half - 3, 22, "Donner au niveau l'habit de l'idée choisie", False, self.spread, words("COMME L'IDÉE", 9))
            add(half, half - 3, 22, "Effacer les habits particuliers de ce niveau", False, self.align, words("TOUT ALIGNER", 9))
            y += 28
        y += 6

        title("ENCRE")
        tt = [t for t in TARGETS if not self.whole or t[0] != "cloud"]
        for k, (t, s, _) in enumerate(tt):
            def aim(t=t): self.target = t; self.rebuild()
            add(k * w / len(tt), w / len(tt) - 3, 24, "Colorer : " + s.lower(), t == self.target, aim, words(s, 9))
        y += 32
        now = i.cloud if self.target == "cloud" else getattr(l, self.target)
        for k, (c, s) in enumerate(INKS): add(k % 6 * box, box - 4, 30, s, now == c, lambda c=c: self.paint(c), lambda p, r, ink, c=c: pot(p, r, css(c)), dy=k // 6 * 34)
        def more(p, r, ink):
            if css(now): pot(p, r, css(now))
            words("…")(p, r, CREAM)
        add(5 * box, box - 4, 30, "Une autre couleur…", bool(now) and now not in [c for c, _ in INKS], lambda: self.other(now), more, dy=34)
        y += 72
        add(0, half - 3, 22, "Revenir à la couleur de la carte", False, lambda: self.paint(None), words("SANS", 9))
        add(half, half - 3, 22, "Donner une couleur de câble à chaque branche principale", False, self.rainbow, words("PAR BRANCHE", 9))
        y += 34

        title("FORME")
        for k, (s, t) in enumerate(SHAPES):
            def shape(p, r, ink, s=s):
                b = inset(r, 7, 8)
                if s is None: words("A", 12)(p, r, ink)
                elif s == "bare": p.fillRect(R(b.x(), b.bottom() - 2, b.width(), 1.5), ink)
                elif s == "hexagon":
                    a, z, u, d, c = b.left(), b.right(), b.top(), b.bottom(), b.center().y()
                    p.strokePath(poly((a + 5, u), (z - 5, u), (z, c), (z - 5, d), (a + 5, d), (a, c)), QPen(ink, 1.5))
                else: p.strokePath(render.outline(Placed(Idea(look=Look(shape=s)), None, 3, 1, b), b), QPen(ink, 1.5))
            add(k * box, box - 4, 28, t, l.shape == s, lambda s=s: self.dress("Forme", lambda k: k.set(shape=s)), shape)
        y += 40

        title("LETTRE")
        bold = render.style(self.depth).bold if l.bold is None else l.bold
        for k, (s, t, on, f) in enumerate((("A−", "Plus petit", False, lambda: self.bigger(-1)), ("A+", "Plus grand", False, lambda: self.bigger(1)), ("B", "Gras (Ctrl+B)", bold, self.bold),
                                           ("I", "Italique", l.italic is True, self.italic), ("⌫", "Effacer toute la mise en forme", False, self.clear))):
            def letter(p, r, ink, s=s):
                if s == "⌫": stamps.symbol(p, "erase", R(r.center().x() - 8, r.center().y() - 8, 16, 16), ink)
                else: words(s, 12)(p, r, ink)
            add(k * w / 5, w / 5 - 4, 26, t, bool(on), f, letter)
        y += 38

        # Tampons et styles nommés n'habillent que des idées.
        if not self.whole:
            title("TAMPONS")
            for k, s in enumerate(stamps.ALL):
                on = s.name in i.icons
                def show(p, r, ink, s=s, on=on):
                    # Choisi : un cadre orange autour d'un fond sombre, sinon les tampons orange s'y perdent.
                    if on: p.fillPath(rounded(inset(r, 2.5), 2.5), rgb(0x141311))
                    stamps.draw(p, s.name, inset(r, 5, 4), CREAM)
                add(k % 6 * box, box - 4, 27, s.label, on, lambda s=s, on=on: self.stamp(s.name, on), show, dy=k // 6 * 31)
            y += (len(stamps.ALL) + 5) // 6 * 31 + 10
            title("STYLES")
            for s in self.editor.map.styles:
                def chip(p, r, ink, s=s):
                    p.fillPath(rounded(R(r.x() + 7, r.center().y() - 6, 18, 12), 3), css(s.look.fill) or css(s.look.edge) or css(s.look.ink) or alpha(ink, 0.3))
                    write(p, s.name, r.x() + 33, r.center().y() - 7, 11, ink, s.look.bold is True, r.width() - 40)
                add(0, w - 3, 26, f"{s.name} — clic droit pour le retirer", i.style == s.name, lambda s=s: self.use_style(s), chip, lambda s=s: self.drop_style(s))
                y += 29
            add(0, w - 3, 26, "Garder l'habit de l'idée choisie comme style", False, self.new_style, words("+ NOUVEAU STYLE", 9.5))
            y += 40

        self.cells = cells
        # Les cases gardées sont réutilisées : celle qu'on vient de cliquer ne disparaît pas sous le doigt.
        for c, b in zip(cells, self.caps): b.show_cell(c)
        for c in cells[len(self.caps):]: self.caps.append(Cap(self, c)); self.caps[-1].show()
        for b in self.caps[len(cells):]: b.hide(); b.deleteLater()
        del self.caps[len(cells):]
        self.setFixedSize(self.WIDTH, int(y))
        self.update()

    def paintEvent(self, e):
        p = QPainter(self)
        p.setRenderHints(HINTS)
        p.fillRect(e.rect(), PANEL)
        for t, y in self.titles: write(p, t, 14, y, 9, ACCENT, True, kern=5)
