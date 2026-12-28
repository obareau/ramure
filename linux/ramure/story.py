"""Raconter une carte : les arrêts, dans l'ordre où on la lit, et ce que la vue montre entre deux."""
import math
import time
from dataclasses import dataclass

from PyQt6.QtCore import QRectF as R, QTimer, Qt
from PyQt6.QtGui import QPainter
from PyQt6.QtWidgets import QStyle, QWidget

from . import render
from .awake import Awake
from .editor import nothing
from .panels import HINTS
from .theme import ACCENT, CREAM, PANEL, alpha, block, rounded


@dataclass(frozen=True)
class Stop:
    """Un arrêt sur une idée ; sans idée, la carte entière."""
    id: str
    branch: int

@dataclass(frozen=True)
class View:
    x: float
    y: float
    scale: float


class Story:
    def __init__(self, source, night=False):
        """Rien de voilé n'y entre, et une branche repliée ne raconte que son titre."""
        m = source.for_players()
        m.root.folded = False
        for i in m.root.all():
            if i.folded: i.children, i.folded = [], False
        self.map, self.base = m, render.Renderer.of(m, night)
        self.base.telling = True
        self.whole, self.up, self.stops, branch = self.base.area, {}, [], 0
        for n in self.base.layout.nodes:
            self.up[n.id] = [n.parent] + self.up.get(n.parent, []) if n.parent else []
            if n.depth == 1: branch += 1
            self.stops.append(Stop(n.id, branch))
        if len(self.stops) > 1: self.stops.append(Stop(None, branch + 1))

    @property
    def last(self): return len(self.stops) - 1
    def _start(self, b): return next(k for k, s in enumerate(self.stops) if s.branch == b)
    def next_branch(self, k): return next((n for n, s in enumerate(self.stops) if n > k and s.branch > self.stops[k].branch), self.last)
    def previous_branch(self, k):
        """Le début de cette branche, ou de la précédente si on y est déjà."""
        a = self._start(self.stops[k].branch)
        return a if a < k or k == 0 else self._start(self.stops[k - 1].branch)
    def text(self, k):
        i = self.map.find(self.stops[k].id) if self.stops[k].id else None
        return i.text if i else "La carte entière"

    def view(self, k, w, h):
        """Où se placer pour un arrêt : l'idée en grand au milieu, ou toute la carte."""
        n = self.base.layout.get(self.stops[k].id) if self.stops[k].id else None
        if not n: return View(self.whole.center().x(), self.whole.center().y(), min(3, w / self.whole.width(), h / self.whole.height()))
        f = n.frame
        return View(f.center().x(), f.center().y(), min(2.6 * min(w / 1000, h / 650), w * 0.62 / f.width(), h * 0.6 / f.height()))

    @staticmethod
    def between(a, b, t, w, h):
        """Entre deux vues, `t` de 0 à 1. Un long trajet prend de la hauteur au milieu, pour qu'on voie où l'on va."""
        if t <= 0: return a
        if t >= 1: return b
        e = t * t * t * (t * (t * 6 - 15) + 10)
        far = math.hypot((b.x - a.x) / w, (b.y - a.y) / h) * min(a.scale, b.scale)
        return View(a.x + (b.x - a.x) * e, a.y + (b.y - a.y) * e, a.scale * (b.scale / a.scale) ** e / (1 + max(0, far - 0.6) * 0.9 * math.sin(math.pi * e)))

    def light(self, k):
        """Ce qu'on raconte est en pleine lumière, ce qui y touche se devine, le reste s'efface."""
        id = self.stops[k].id
        return {n.id: 0.5 if n.id in self.up[id] or n.parent == id else 0.14 for n in self.base.layout.nodes if n.id != id} if id else {}

    def draw(self, p, v, w, h, frm, to, t):
        r, a, b, t = self.base, self.light(frm), self.light(to), min(1, max(0, t))
        def mix(id): x, y = a.get(id, 1), b.get(id, 1); return x + (y - x) * t
        r.fades = {n.id: mix(n.id) for n in r.layout.nodes}
        r.arrow_fades = {x.id: max(0.14, min(mix(x.frm), mix(x.to))) for x in r.arrows}
        r.selected, r.scale = self.stops[frm if t < 0.5 else to].id, v.scale
        r.clip = area = R(v.x - w / 2 / v.scale, v.y - h / 2 / v.scale, w / v.scale, h / v.scale)
        p.save()
        p.translate(w / 2, h / 2)
        p.scale(v.scale, v.scale)
        p.translate(-v.x, -v.y)
        render.paper(p, area, r.palette, v.scale)
        r.draw(p)
        p.restore()


class Teller(QWidget):
    """Le récit en plein écran. Clavier, souris ou télécommande."""
    GLIDE, HELP = 0.85, 5.0
    def __init__(self, story):
        super().__init__(None, Qt.WindowType.Window | Qt.WindowType.FramelessWindowHint)
        self.story, self.closed = story, nothing
        self.at = self.frm = 0
        self.start, self.clock, self.helped, self.last = None, 1.0, 0.0, 0.0
        self.setWindowTitle("Récit")
        self.setAttribute(Qt.WidgetAttribute.WA_OpaquePaintEvent)
        self.setAccessibleName("Récit de la carte : " + story.text(0))
        self.awake, self.timer = Awake("Récit d'une carte"), QTimer(self, interval=16)
        self.timer.timeout.connect(self._frame)

    def open(self, screen=None):
        if screen: self.setScreen(screen); self.setGeometry(screen.geometry())
        self.awake.start()
        self.setCursor(Qt.CursorShape.BlankCursor)
        self.setMouseTracking(True)
        self.showFullScreen()
        self.activateWindow()
        self.setFocus()
        self._run()
    def closeEvent(self, e):
        self.timer.stop()
        self.awake.stop()
        super().closeEvent(e)
        self.closed()

    @property
    def now(self):
        to = self.story.view(self.at, self.width(), self.height())
        return Story.between(self.start, to, self.clock, self.width(), self.height()) if self.start else to
    def go(self, k):
        if not 0 <= k < len(self.story.stops) or k == self.at: return
        # Un appui en plein trajet repart d'où l'on est.
        self.start, self.frm, self.at = self.now, self.at, k
        self.clock = 1.0 if self.style().styleHint(QStyle.StyleHint.SH_Widget_Animation_Duration) == 0 else 0.0
        self.helped = max(self.helped, self.HELP - 0.6)
        self.setAccessibleName(self.story.text(k))
        self.setCursor(Qt.CursorShape.BlankCursor)
        self.update()
        self._run()
    def step(self, dt):
        """Avance le trajet et l'aide. Faux quand plus rien ne bouge."""
        self.clock, self.helped = min(1, self.clock + dt / self.GLIDE), self.helped + dt
        self.update()
        return self.clock < 1 or self.helped < self.HELP
    def _run(self):
        if not self.timer.isActive(): self.last = time.monotonic(); self.timer.start()
    def _frame(self):
        now = time.monotonic()
        if not self.step(min(0.1, now - self.last)): self.timer.stop()
        self.last = now

    def mouseMoveEvent(self, _): self.setCursor(Qt.CursorShape.ArrowCursor)
    def mousePressEvent(self, e): self.go(self.at + (1 if e.button() == Qt.MouseButton.LeftButton else -1))
    def keyPressEvent(self, e):
        K, k, s = Qt.Key, e.key(), self.story
        if k in (K.Key_Right, K.Key_Space, K.Key_Return, K.Key_Enter, K.Key_PageDown): self.go(self.at + 1)
        elif k in (K.Key_Left, K.Key_Backspace, K.Key_PageUp): self.go(self.at - 1)
        elif k == K.Key_Down: self.go(s.next_branch(self.at))
        elif k == K.Key_Up: self.go(s.previous_branch(self.at))
        elif k == K.Key_Home: self.go(0)
        elif k == K.Key_End: self.go(s.last)
        elif k == K.Key_Escape: self.close()

    def paintEvent(self, _):
        w, h, p = self.width(), self.height(), QPainter(self)
        p.setRenderHints(HINTS)
        self.story.draw(p, self.now, w, h, self.frm, self.at, self.clock)
        # Un filet dit où l'on en est.
        if self.story.last > 0: p.fillRect(R(0, h - 4, w * (self.frm + (self.at - self.frm) * self.clock) / self.story.last, 4), ACCENT)
        a = min(1, max(0, (self.HELP - self.helped) / 0.6))
        if a <= 0: return
        b = block("→  idée suivante     ↓  branche suivante     Échap  quitter", 14, True)
        box = R(w / 2 - b.w / 2 - 18, h - 74, b.w + 36, 40)
        p.fillPath(rounded(box, 8), alpha(PANEL, 0.94 * a))
        b.draw(p, box.x() + 18, box.center().y() - b.h / 2, alpha(CREAM, a))
