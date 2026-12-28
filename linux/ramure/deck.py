"""La piste de dés et l'écran du MJ."""
import math
import time

from PyQt6.QtCore import QPointF as P, QRectF as R, QSize, QTimer, Qt, pyqtSignal
from PyQt6.QtGui import QPainter, QPainterPath, QPen, QTransform
from PyQt6.QtWidgets import QAbstractButton, QStyle, QWidget

from . import render
from .dice import Combat, Dice, Gauge, Throw, rng
from .model import flat
from .panels import HINTS, KeyCap, pour
from .theme import ACCENT, CREAM, DARK, WHITE, alpha, block, centered, inset, poly, rgb, rounded, write


def shape(sides, r):
    """Silhouette du dé selon son nombre de faces."""
    n, turn = (3, -math.pi / 2) if sides <= 4 else (4, math.pi / 4) if sides == 6 else (4, 0) if sides in (8, 10, 100) else (5, -math.pi / 2) if sides == 12 else (6, -math.pi / 2)
    return poly(*((math.cos(turn + k * 2 * math.pi / n) * r, math.sin(turn + k * 2 * math.pi / n) * r + (6 if n == 3 else 0)) for k in range(n)))

def coin(r):
    p = QPainterPath()
    p.addEllipse(P(0, 0), r, r)
    return p


class Tray(QWidget):
    """Le dé qui roule, puis son résultat."""
    SIZE = QSize(320, 150)
    def __init__(self, parent=None):
        super().__init__(parent)
        self.now, self.past, self.note, self.spin, self.face, self.done = None, [], "", 0.0, 1, None
        self.resize(self.SIZE)
        self.setToolTip("Cliquer pour ranger le dé")
        self.setCursor(Qt.CursorShape.PointingHandCursor)
        self.timer, self.rest = QTimer(self, interval=33), QTimer(self, interval=15000, singleShot=True)
        self.timer.timeout.connect(self._turn)
        self.rest.timeout.connect(self.hide)
        self.hide()
    def mousePressEvent(self, _): self.rest.stop(); self.hide()
    def close(self): self.timer.stop(); self.rest.stop(); return True
    @property
    def rolling(self): return self.timer.isActive()

    def say(self, s):
        if self.rolling: return
        self.now, self.note = None, s
        self._up(s)
        self.rest.start()
    def _up(self, s):
        self.setAccessibleName(s)
        self.show()
        self.raise_()
        self.update()

    def roll(self, t, name, done=None):
        """Fait rouler le dé puis appelle `done`. Un lancer à la fois."""
        if self.rolling: return
        if self.now: self.past = [self.now[0].line(self.now[1])] + self.past[:2]
        self.now, self.note, self.done, self.start = (t, name), "", done, time.monotonic()
        self.rest.stop()
        self._up("Le dé roule")
        if self.style().styleHint(QStyle.StyleHint.SH_Widget_Animation_Duration) == 0: self._land()
        else: self.timer.start()
    def _turn(self):
        x, d = (time.monotonic() - self.start) / 0.75, self.now[0].dice
        if x >= 1: self._land(); return
        self.spin, self.face = (1 - x) ** 2 * 11, rng.randint(d.low, max(d.low, d.high))
        self.update()
    def _land(self):
        self.timer.stop()
        t, name = self.now
        self.spin, self.face = 0, t.total
        self._up(t.line(name))
        self.rest.start()
        done, self.done = self.done, None
        if done: done()

    def paintEvent(self, _):
        p = QPainter(self)
        p.setRenderHints(HINTS)
        # Le dé des joueurs grandit avec l'écran.
        k = self.width() / self.SIZE.width()
        p.scale(k, k)
        b = rounded(R(1, 1, 318, 148), 8)
        p.fillPath(b, rgb(0x141311, 0.96))
        p.strokePath(b, QPen(rgb(0x484848), 1))
        if not self.now:
            block(self.note, 12, True, width=290).draw(p, 18, 58, CREAM)
            return
        (t, name), mid, s = self.now, P(56, 54), self.spin
        p.save()
        p.translate(mid.x() + math.sin(s * 1.7) * 8, mid.y() - abs(math.sin(s * 1.3)) * 10)
        # Une pièce tourne sur elle-même, un dé roule.
        if t.coin: p.scale(1, max(0.12, abs(math.cos(s * 2.2))))
        else: p.rotate(math.degrees(s))
        q = coin(38) if t.coin else shape(t.dice.sides, 38)
        for n in (3, 2, 1): p.fillPath(q.translated(0, n * 2), rgb(0, 0.14))
        p.fillPath(q, ACCENT)
        p.setClipPath(q)
        render.weave(p, Throw.side(self.face) if t.coin else t.dice.text, R(-38, 14, 76, 26), rgb(0xC2540A))
        p.restore()
        # Pièce sur la tranche : rien à lire.
        if not t.coin or abs(math.cos(s * 2.2)) > 0.6:
            centered(p, Throw.side(self.face).upper() if t.coin else str(self.face), mid, 15 if t.coin or self.face > 999 else 18 if self.face > 99 else 24, DARK, True)
        write(p, t.title + ("" if self.rolling or not t.detail else " = " + t.detail), 108, 18, 11, ACCENT, True, 200)
        if self.rolling: write(p, "…", 108, 36, 24, CREAM, True)
        elif name: b = block(name, 14, True, width=200); b.draw(p, 108, 36, CREAM, 2 * b.line)
        else: write(p, Throw.side(t.total) if t.coin else str(t.total), 108, 36, 24, CREAM, True)
        for k, l in enumerate(self.past): write(p, l, 18, 101 + k * 14, 9.5, alpha(CREAM, 0.55 - k * 0.13), False, 290)


class Chip(QAbstractButton):
    """Petite touche plate : un choix, un cran, ou un dé."""
    def __init__(self, parent, face, name, hint, act):
        super().__init__(parent)
        self.face, self._lit = face, False
        self.setToolTip(hint)
        self.setAccessibleName(name)
        self.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self.clicked.connect(lambda: act())
    def light(self, v): self._lit = v; self.update()
    def paintEvent(self, _):
        p, r, down = QPainter(self), R(self.rect()), self.isDown()
        p.setRenderHints(HINTS)
        if isinstance(self.face, str):
            q = rounded(inset(r, 0.5), 4)
            p.fillPath(q, ACCENT if self._lit else rgb(0x1D1B19 if down else 0x2B2926))
            p.strokePath(q, QPen(alpha(WHITE, 0.12), 1))
            centered(p, self.face, r.center(), 13 if len(self.face) < 3 else 9, DARK if self._lit else CREAM, True)
            return
        n, mid = self.face, P(r.center().x(), 23 + (2 if down else 0))
        q, name = (coin(17), "PILE/FACE") if n == 0 else (shape(n, 19), "d%" if n == 100 else f"d{n}")
        q = QTransform.fromTranslate(mid.x(), mid.y()).map(q)
        for k in (2, 1) if not down else (1,): p.fillPath(q.translated(0, k * 1.6), rgb(0, 0.35))
        p.fillPath(q, CREAM)
        p.save()
        p.setClipPath(q)
        render.weave(p, name, R(mid.x() - 20, mid.y() + 7, 40, 14), ACCENT)
        p.restore()
        centered(p, "½" if n == 0 else "%" if n == 100 else str(n), mid + P(0, -2 if n == 0 else 3 if n == 4 else 0), 13 if n == 0 else 12, DARK, True)
        centered(p, name, P(r.center().x(), 51), 8.5, alpha(CREAM, 0.75), True)


class Strip(QWidget):
    """La file du combat : une fiche par combattant, celui qui joue en premier."""
    WIDE = 116
    pick, score, life = pyqtSignal(str), pyqtSignal(str), pyqtSignal(str)
    def __init__(self, parent):
        super().__init__(parent)
        self.fight = self.map = None
        self.setToolTip("Cliquer un combattant va à son idée ; son initiative ou ses points se changent d'un clic")
    @property
    def cards(self):
        l = [(f, self.map.find(f.id)) for f in (self.fight.queue if self.fight else [])]
        l = [(f, i, R(k * (self.WIDE + 6), 0, self.WIDE, 88)) for k, (f, i) in enumerate(x for x in l if x[1])]
        return [x for x in l if x[2].right() <= self.width()]
    def mousePressEvent(self, e):
        q = e.position()
        for f, i, b in self.cards:
            if b.contains(q):
                (self.score if q.y() < 30 and q.x() < b.x() + 40 else self.life if q.y() > 58 and Combat.life(i) is not None else self.pick).emit(f.id)
                return
    def paintEvent(self, _):
        p = QPainter(self)
        p.setRenderHints(HINTS)
        if not self.fight:
            block("Choisis des idées, ou celle qui contient les combattants, puis COMBAT. « Init : +3 » donne un bonus, « PV : 12/12 » une jauge.", 10.5, width=max(60, self.width())).draw(p, 0, 0, alpha(CREAM, 0.6))
            return
        l = self.cards
        for k, (f, i, b) in enumerate(l):
            on, down, x, w = k == 0, Combat.down(i), b.x() + 9, b.width() - 16
            ink, q = DARK if on else alpha(CREAM, 0.4 if down else 1), rounded(inset(b, 1), 5)
            p.fillPath(q, ACCENT if on else rgb(0x2B2926))
            p.strokePath(q, QPen(alpha(WHITE, 0.14), 1))
            write(p, str(f.score), x, 8, 16, ink, True)
            if on or down: write(p, "À TERRE" if down else "JOUE", b.x() + 52, 12, 9, ink, True)
            write(p, flat(i.text), x, 36, 11, ink, True, w)
            n = Combat.life(i)
            if n is not None:
                g = Gauge.read(i.attributes[n].value)
                write(p, f"{i.attributes[n].name} {g.now}/{g.top}", x, 58, 9.5, ink, True, w)
                p.fillRect(R(x, 74, b.width() - 18, 5), alpha(ink, ink.alphaF() * 0.25))
                p.fillRect(R(x, 74, (b.width() - 18) * g.now / g.top, 5), ink)
        more = len(self.fight.order) - len(l)
        if more > 0 and l and l[-1][2].right() + 24 <= self.width(): write(p, f"+{more}", l[-1][2].right() + 6, 36, 11, CREAM, True)


class Lines(QWidget):
    """Le journal, le plus récent en haut."""
    def __init__(self, parent): super().__init__(parent); self.lines = []
    def show_lines(self, l):
        self.lines = l
        self.setToolTip("\n".join(l))
        self.setAccessibleName("\n".join(l) or "Journal vide")
        self.update()
    def paintEvent(self, _):
        p = QPainter(self)
        p.setRenderHints(HINTS)
        for k, s in enumerate(self.lines or ["Rien pour l'instant."]): write(p, s, 0, k * 15, 10, alpha(CREAM, 1 if k == 0 and self.lines else 0.55), False, self.width())


class Deck(QWidget):
    """L'écran du MJ, posé sous la carte : les dés, le combat, ce que voient les joueurs, le journal."""
    HEIGHT, LEFT = 172, 404
    cast, flip = pyqtSignal(object, int), pyqtSignal()
    def __init__(self, w):
        super().__init__()
        self.count, self.mod, self.edge = 1, 0, 0
        K = KeyCap
        self.draw = K("die", "TIRER", "Tirer au sort parmi les enfants de l'idée, ou lancer le dé qui y est écrit (Ctrl+R)", w.roll_dice)
        self.open = K("group", "DÉS VUS", "Montrer aussi les lancers aux joueurs", w.toggle_open_dice)
        self.screen = K("screen", "JOUEURS", "Ouvrir ou fermer la vue des joueurs (Ctrl+Alt+J)", w.toggle_players)
        self.big = K("big", "EN GRAND", "Montrer cette idée en grand aux joueurs (Ctrl+Maj+M)", w.show_big)
        self.curtain = K("curtain", "RIDEAU", "Cacher tout l'écran des joueurs, ou le rouvrir (Ctrl+Maj+B)", w.toggle_curtain)
        self.fight = K("swords", "COMBAT", "Faire entrer en combat les idées choisies, ou les enfants de l'idée : d20 + attribut Init", w.enter_combat)
        self.next = K("next", "SUIVANT", "Au tour du suivant encore debout (Ctrl+Maj+T)", w.next_turn)
        self.end = K("flag", "FIN", "Finir le combat", w.end_combat)
        self.keep = K("folder", "RANGER", "Ranger le journal dans la carte, voilé, et en commencer un neuf", w.keep_journal)
        for k in (self.draw, self.open, self.screen, self.big, self.curtain, self.fight, self.next, self.end, self.keep): k.setParent(self)
        def throw(n): self.cast.emit(Dice(self.count if not self.edge else 1, n, self.mod), self.edge)
        self.dice = [Chip(self, n, f"Lancer d{n}", f"Lancer d{n}, avec le nombre, le bonus et l'avantage réglés dessous", lambda n=n: throw(n)) for n in (4, 6, 8, 10, 12, 20, 100)]
        self.dice.append(Chip(self, 0, "Pile ou face", "Pile ou face ; départage deux idées choisies, ou deux enfants (Ctrl+Maj+R)", self.flip.emit))
        def by(k, d): return lambda: self._change(**{k: d})
        self.steps = [Chip(self, "−", "Un dé de moins", "Un dé de moins", by("count", -1)), Chip(self, "+", "Un dé de plus", "Un dé de plus", by("count", 1)),
                      Chip(self, "−", "Bonus moins un", "Baisser le bonus", by("mod", -1)), Chip(self, "+", "Bonus plus un", "Monter le bonus", by("mod", 1))]
        self.edges = [Chip(self, s, h, h, by("edge", e)) for e, s, h in ((-1, "DÉSAV.", "Désavantage : deux dés, on garde le plus bas"), (1, "AVANT.", "Avantage : deux dés, on garde le plus haut"))]
        self.strip, self.log, self.turn = Strip(self), Lines(self), None

    def _change(self, count=0, mod=0, edge=0):
        self.count, self.mod = min(20, max(1, self.count + count)), min(99, max(-99, self.mod + mod))
        if count > 0: self.edge = 0
        if edge:
            self.edge = 0 if self.edge == edge else edge
            if self.edge: self.count = 1
        self.edges[0].light(self.edge < 0)
        self.edges[1].light(self.edge > 0)
        self.update()

    def show_game(self, fight, m, journal):
        s = self.strip
        s.fight, s.map, self.turn = fight, m, fight and fight.round
        s.setAccessibleName(f"Combat, tour {fight.round} : " + ", ".join(flat(m.find(f.id).text) for f in fight.queue if m.find(f.id)) if fight else "Aucun combat")
        for k in (self.next, self.end): k.setEnabled(bool(fight))
        self.keep.setEnabled(bool(journal.lines))
        self.log.show_lines(journal.lines[:-7:-1])
        s.update()
        self.update()

    @property
    def right(self): return self.width() - 226
    def resizeEvent(self, _):
        for k, d in enumerate(self.dice): d.setGeometry(14 + k * 46, 24, 58 if k == 7 else 44, 58)
        for c, x in zip(self.steps, (14, 72, 104, 170)): c.setGeometry(x, 90, 24, 24)
        for c, x in zip(self.edges, (214, 288)): c.setGeometry(x, 90, 70, 24)
        def row(l, x):
            for k in l: k.move(x, 122); x += k.width() + 5
        row((self.draw, self.open, self.screen, self.big, self.curtain), 14)
        row((self.fight, self.next, self.end), self.LEFT)
        row((self.keep,), self.right + 10)
        self.strip.setGeometry(self.LEFT, 24, max(0, self.right - self.LEFT - 14), 92)
        self.log.setGeometry(self.right + 10, 24, 204, 92)

    def paintEvent(self, _):
        p, r = QPainter(self), R(self.rect())
        p.setRenderHints(HINTS)
        pour(p, r, 0x22201D, 0x131210)
        p.fillRect(R(0, 0, r.width(), 1), alpha(ACCENT, 0.55))
        for x in (self.LEFT - 12, self.right): p.fillRect(R(x, 12, 1, r.height() - 24), alpha(WHITE, 0.08))
        for s, x in (("DÉS", 14), (f"COMBAT · TOUR {self.turn}" if self.turn else "COMBAT", self.LEFT), ("JOURNAL", self.right + 10)): write(p, s, x, 8, 9, ACCENT, True, kern=3)
        centered(p, f"×{2 if self.edge else self.count}", P(55, 102), 11, CREAM, True)
        centered(p, f"−{-self.mod}" if self.mod < 0 else f"+{self.mod}", P(149, 102), 11, CREAM, True)
