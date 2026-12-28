"""La carte à l'écran : dessin, souris, clavier, saisie."""
import math
import os
import time
from collections import namedtuple

from PyQt6.QtCore import QEvent, QMimeData, QPointF as P, QRectF as R, QTimer, QUrl, Qt
from PyQt6.QtDBus import QDBusConnection, QDBusMessage
from PyQt6.QtGui import QDesktopServices, QFont, QKeySequence, QPainter, QPalette, QPen, QTextBlockFormat, QTextCursor
from PyQt6.QtWidgets import QApplication, QFrame, QStyle, QTextEdit, QWidget

from . import formats, patch, pictures, render, sound
from .canon import vault
from .dice import Gauge
from .editor import nothing
from .layout import Layout
from .model import SIGNALS, Arrow, Attribute, Clip, Idea, Picture, Spot, lines, valid_id
from .theme import ACCENT, CREAM, DARK, DAY, NIGHT, SHINE, alpha, block, centered, css, disc, inset, metrics, mono, rounded, rgb

K, M = Qt.Key, Qt.KeyboardModifier
CTRL, SHIFT, ALT, NONE = M.ControlModifier, M.ShiftModifier, M.AltModifier, M.NoModifier
UNDO, REDO = QKeySequence.StandardKey.Undo, QKeySequence.StandardKey.Redo
MIME = "application/x-ramure-idee"
Target = namedtuple("Target", "node jack")
Pill = namedtuple("Pill", "text box")
INK_BOX, EDGE = rgb(0x141311, 0.95), rgb(0x484848)


def mods(e): return e.modifiers() & (CTRL | SHIFT | ALT | M.MetaModifier)
def beep(): QApplication.beep()
def dist(a, b): return math.hypot(a.x() - b.x(), a.y() - b.y())


class Field(QTextEdit):
    """Champ de saisie posé sur l'idée qu'on écrit."""
    def __init__(self, parent, on_key, on_leave):
        super().__init__(parent)
        self.on_key, self.on_leave = on_key, on_leave
        self.setAcceptRichText(False)
        self.setFrameShape(QFrame.Shape.NoFrame)
        self.setHorizontalScrollBarPolicy(Qt.ScrollBarPolicy.ScrollBarAlwaysOff)
        self.setVerticalScrollBarPolicy(Qt.ScrollBarPolicy.ScrollBarAlwaysOff)
        self.setStyleSheet("QTextEdit{background:transparent;border:0}")
        self.viewport().setAutoFillBackground(False)
        self.document().setDocumentMargin(0)
        self.setAccessibleName("Texte de l'idée")
    def event(self, e):
        if e.type() == QEvent.Type.ShortcutOverride:
            # Annuler passe par le menu : les frappes d'abord, la carte ensuite.
            if e.matches(UNDO) or e.matches(REDO): e.ignore(); return False
            if e.key() in (K.Key_Return, K.Key_Enter, K.Key_Tab, K.Key_Backtab, K.Key_Escape): e.accept(); return True
        # Tab ne doit pas sauter au bouton suivant.
        if e.type() == QEvent.Type.KeyPress and e.key() in (K.Key_Tab, K.Key_Backtab): self.keyPressEvent(e); return True
        return super().event(e)
    def keyPressEvent(self, e):
        if not self.on_key(e): super().keyPressEvent(e)
    def focusOutEvent(self, e):
        super().focusOutEvent(e)
        F = Qt.FocusReason
        if e.reason() not in (F.PopupFocusReason, F.ActiveWindowFocusReason, F.MenuBarFocusReason): self.on_leave()


class Canvas(QWidget):
    def __init__(self, editor):
        super().__init__()
        self.editor = editor
        # Vue des joueurs : rien n'est choisi ni survolé, et la carte peut remplir un grand écran.
        self.display = False
        self._night, self.layout_ = False, Layout()
        self.shown, self.fades = {}, {}
        self.scale, self.eye, self.goal, self.needs_fit = 1.0, P(0, 0), None, True
        self.hovered = self.focus = self.linking = self.plugging = self.notice = self.lasso = None
        self._hits = self._filter = self._arrow = self.signal = None
        self._patching = self.loose = False
        self.zoomed = self.writing = self.edit_arrow = self.lost = self.open_card = nothing
        self.context_menu = self.arrow_menu = self.home = nothing
        self.pointer, self.grab, self.drag_point, self.floating, self.drop, self.lifted = P(), P(), P(), False, None, set()
        self.press = ("none",)
        self.field = self.editing = None
        self.fresh = False
        self._field_scale = 0
        self.setMouseTracking(True)
        self.setFocusPolicy(Qt.FocusPolicy.StrongFocus)
        self.setAcceptDrops(True)
        self.setAccessibleName("Carte")
        self.setAttribute(Qt.WidgetAttribute.WA_OpaquePaintEvent)
        self.timer = QTimer(self, interval=16)
        self.timer.timeout.connect(self._frame)
        self.notice_timer = QTimer(self, singleShot=True, interval=2500)
        self.notice_timer.timeout.connect(self._hush)
        for s in (sound.player.changed, sound.waves.ready, vault.ready): s.connect(self.update)

    # réglages qui redessinent

    @property
    def night(self): return self._night
    @night.setter
    def night(self, v): self._night = v; self.style_field(); self.update()
    @property
    def hits(self): return self._hits
    @hits.setter
    def hits(self, v): self._hits = v; self.update()
    @property
    def filter(self): return self._filter
    @filter.setter
    def filter(self, v):
        """Quand il est là, seules ces idées et leurs parents restent à l'écran."""
        if v != self._filter: self._filter = v; self.reload(); self.fit()
    @property
    def arrow(self): return self._arrow
    @arrow.setter
    def arrow(self, v): self._arrow = v; self.update()
    @property
    def patching(self): return self._patching
    @patching.setter
    def patching(self, v): self._patching = v; self.update()
    @property
    def pal(self): return NIGHT if self._night else DAY

    # repères

    @property
    def mid(self): return P(self.width() / 2, self.height() / 2)
    def to_view(self, p):
        if isinstance(p, R):
            q = self.to_view(p.topLeft())
            return R(q.x(), q.y(), p.width() * self.scale, p.height() * self.scale)
        return (p - self.eye) * self.scale + self.mid
    def to_map(self, p): return (p - self.mid) / self.scale + self.eye
    def visible_map(self, w=None, h=None):
        w, h = (w or self.width()) / self.scale, (h or self.height()) / self.scale
        return R(self.eye.x() - w / 2, self.eye.y() - h / 2, w, h)
    def frame_of(self, n): return self.shown.get(n.id) or n.frame

    # mise à jour

    def reload(self):
        m = self.editor.map
        if self.focus and not (m.find(self.focus) and m.find(self.focus).find(self.editor.selection)): self.focus = None
        lay = self.layout_ = Layout(self.shown_map(), render.size)
        if self._arrow and not m.arrow(self._arrow): self._arrow = None
        for n in lay.nodes:
            if n.id in self.shown: continue
            up = self.shown.get(n.parent)
            if self.needs_fit or not up: self.shown[n.id] = R(n.frame)
            # Une idée neuve pousse depuis le bout de son parent ; un résumé, depuis son accolade.
            elif n.id in lay.braces: self.shown[n.id], self.fades[n.id] = n.frame.translated(-n.side * 20, 0), 0
            else:
                w, h = n.frame.width(), n.frame.height()
                self.shown[n.id] = R(up.right() if n.side > 0 else up.left() - w, up.center().y() - h / 2, w, h)
                self.fades[n.id] = 0
        for id in [k for k in self.shown if k not in lay.index]:
            del self.shown[id]
            self.fades.pop(id, None)
        if self.needs_fit and self.width() > 50: self.needs_fit = False; self.fit(False)
        self.animate()

    @property
    def two_sided(self): return self.focus is None and self.editor.map.two_sided

    def shown_map(self):
        """La part de la carte à montrer : tout, une branche isolée, ou ce que garde le filtre."""
        m = self.editor.map.shallow()
        if self.focus:
            m.root = m.find(self.focus).shallow()
            m.root.folded, m.two_sided = False, False
        if self._filter is not None:
            r = m.root.filtered(self._filter)
            if not r:
                r = m.root.shallow()
                r.children = []
            m.root = r
        return m

    def isolate(self, id):
        self.editor.finish_typing()
        if id and not self.editor.map.find(id).find(self.editor.selection): self.editor.select(id)
        self.focus = None if id == self.editor.map.root.id else id
        self.needs_fit = True
        self.reload()

    def selection_changed(self):
        self.follow()
        n = self.layout_.get(self.editor.selection)
        if n: self.setAccessibleDescription(n.idea.text + (", fait" if n.idea.done else "") + (", voyant allumé" if n.idea.lamp else "") + (f", {n.hidden} idées repliées" if n.hidden else ""))
        self.update()

    def resizeEvent(self, e):
        old = e.oldSize()
        whole = old.width() > 50 and self.visible_map(old.width(), old.height()).contains(self.layout_.bounds)
        if self.width() > 50 and self.layout_.nodes:
            if self.needs_fit: self.needs_fit = False; self.fit(False)
            # Si on voyait toute la carte, on la voit toujours.
            elif whole and not self.field and not self.visible_map().contains(self.layout_.bounds): self.fit(False)
        self.place_field()

    @property
    def still(self): return self.style().styleHint(QStyle.StyleHint.SH_Widget_Animation_Duration) == 0

    def animate(self):
        self.update()
        if self.still: self.step(1000)
        elif not self.timer.isActive():
            self.last = time.monotonic()
            self.timer.start()
    def _frame(self):
        now = time.monotonic()
        if not self.step(now - self.last): self.timer.stop()
        self.last = now

    def step(self, dt):
        """Avance d'un pas vers la disposition voulue. Faux quand tout est en place."""
        k, moving = 1 - math.exp(-min(dt, 1000) * 15), False
        def near(a, b, e):
            nonlocal moving
            if abs(a - b) < e: return b
            moving = True
            return a + (b - a) * k
        for n in self.layout_.nodes:
            f, g = self.shown.get(n.id), n.frame
            if f is None: continue
            if f != g:
                x, y = near(f.x(), g.x(), 0.2), near(f.y(), g.y(), 0.2)
                # La taille suit tout de suite : le texte doit toujours tenir dedans.
                if n.side < 0 and f.width() != g.width(): x += f.width() - g.width()
                self.shown[n.id] = R(x, y, g.width(), g.height())
            if n.id in self.fades:
                v = near(self.fades[n.id], 1, 0.02)
                if v >= 1: del self.fades[n.id]
                else: self.fades[n.id] = v
        if self.goal:
            e, s = self.goal
            self.eye, self.scale = P(near(self.eye.x(), e.x(), 0.3), near(self.eye.y(), e.y(), 0.3)), near(self.scale, s, 0.002)
            self.zoomed()
            if self.eye == e and self.scale == s: self.goal = None
        self.place_field()
        self.update()
        return moving

    # point de vue

    def look(self, p, s, animated=True):
        if animated: self.goal = p, s; self.animate(); return
        self.goal, self.eye, self.scale = None, p, s
        self.zoomed()
        self.place_field()
        self.update()

    def fit(self, animated=True):
        b = inset(self.layout_.bounds, -50, -45)
        self.look(b.center(), min(3 if self.display else 1.15, max(0.08, min(self.width() / b.width(), self.height() / b.height()))), animated)

    def zoom(self, k, around=None, animated=False):
        p = around or self.mid
        m, s = self.to_map(p), min(4, max(0.08, self.scale * k))
        self.look(m - (p - self.mid) / s, s, animated)

    def follow(self):
        """Garde l'idée choisie à l'écran, sans bouger si elle y est déjà."""
        n = self.layout_.get(self.editor.selection)
        if self.display or not n or self.width() <= 50: return
        e, s = self.goal or (self.eye, self.scale)
        w, h, x, y, f = self.width() / 2 / s - 50 / s, self.height() / 2 / s - 40 / s, e.x(), e.y(), n.frame
        if f.right() > x + w: x = f.right() - w
        if f.left() < x - w: x = f.left() + w
        if f.bottom() > y + h: y = f.bottom() - h
        if f.top() < y - h: y = f.top() + h
        if P(x, y) != e: self.look(P(x, y), s)

    def wheelEvent(self, e):
        d, fine = P(e.pixelDelta()), True
        if d.isNull(): d, fine = P(e.angleDelta()) / 120, False
        if e.modifiers() & CTRL: self.zoom(math.exp(d.y() * (0.01 if fine else 0.15)), e.position())
        else:
            if e.modifiers() & SHIFT and not d.x(): d = P(d.y(), 0)
            self.look(self.eye - d * ((1 if fine else 60) / self.scale), self.scale, False)
        e.accept()

    def event(self, e):
        if e.type() == QEvent.Type.NativeGesture:
            if e.gestureType() == Qt.NativeGestureType.ZoomNativeGesture: self.zoom(1 + e.value(), e.position())
            elif e.gestureType() == Qt.NativeGestureType.SmartZoomNativeGesture: self.fit()
            return True
        if e.type() == QEvent.Type.KeyPress and e.key() in (K.Key_Tab, K.Key_Backtab): self.keyPressEvent(e); return True
        return super().event(e)

    # dessin

    def renderer(self):
        r = render.Renderer(self.layout_, self.pal, self.editor.map.images, self.editor.map.arrows)
        r.frames = self.shown
        return r

    def paintEvent(self, _):
        p = QPainter(self)
        p.setRenderHints(QPainter.RenderHint.Antialiasing | QPainter.RenderHint.TextAntialiasing)
        p.save()
        p.translate(self.mid)
        p.scale(self.scale, self.scale)
        p.translate(-self.eye)
        area = self.visible_map()
        render.paper(p, area, self.pal, self.scale)
        r = self.renderer()
        r.fades, r.hits, r.scale, r.clip, r.lifted, r.editing, r.arrow = self.fades, self._hits, self.scale, area, self.lifted, self.editing, self._arrow
        r.home, r.playing, r.paused, r.progress = self.home(), sound.player.idea, not sound.player.playing, sound.player.progress
        if not self.display: r.selected, r.hovered, r.chosen, r.patching = self.editor.selection, self.hovered, set(self.editor.chosen), self._patching
        r.draw(p)
        n = self.layout_.get(self.linking)
        if n:
            t = self.node_at(self.pointer)
            render.draw_arrow(p, render.bow(self.frame_of(n), self.frame_of(t) if t and t.id != n.id else R(self.pointer.x() - 5, self.pointer.y() - 5, 10, 10)), ACCENT, 2.2, False, False)
        if self.plugging:
            id, j = self.plugging
            n, t = self.layout_.get(id), self.target(self.pointer)
            a = n and render.hole(j, n, self.frame_of(n))
            b = t and t.jack and render.hole(t.jack, t.node, self.frame_of(t.node))
            if a: render.draw_patch(p, render.hang(a, b or self.pointer), css(patch.CSS[self.signal or patch.guess(j.name, t and t.jack and t.jack.name)]), False, self.scale)
        if self.lasso is not None:
            p.fillRect(self.lasso, alpha(ACCENT, 0.12))
            p.setPen(QPen(ACCENT, 1.5 / self.scale))
            p.drawRect(self.lasso)
        if self.press[0] == "drag": self.draw_drag(p, self.press[1])
        p.restore()
        self.draw_overview(p)
        self.draw_picker(p)
        b = self.pill
        if b:
            p.fillPath(rounded(b.box, 14), ACCENT)
            centered(p, b.text, b.box.center(), 11, DARK, True)

    @property
    def pill(self):
        """Bandeau en haut : ce qui est en cours, et comment en sortir."""
        if self.notice: t = self.notice
        elif self.linking: t = "Clique l'idée à relier — Échap abandonne"
        elif self.focus and self.editor.map.find(self.focus): t = "◂ Toute la carte   ·   " + lines(self.editor.map.find(self.focus).text)[0][:40]
        else: return None
        w = block(t, 11, True).w + 28
        return Pill(t, R(self.width() / 2 - w / 2, 58 if self._patching else 12, w, 28))

    def say(self, s):
        if not s: return
        beep()
        self.notice = s
        self.notice_timer.start()
        self.update()
    def _hush(self): self.notice = None; self.update()

    # patch

    @property
    def picker(self):
        """Le râtelier : la couleur du prochain câble."""
        if not self._patching or self.display: return []
        l, w = (None, *SIGNALS), 62
        return [(s, R(self.width() / 2 - w * len(l) / 2 + k * w, 10, w, 40)) for k, s in enumerate(l)]

    def draw_picker(self, p):
        l = self.picker
        if not l: return
        q = rounded(inset(l[0][1].united(l[-1][1]), -8, 0), 6)
        p.fillPath(q, INK_BOX)
        p.strokePath(q, QPen(EDGE, 1))
        for s, b in l:
            on, h = s == self.signal, P(b.center().x(), b.y() + 14)
            if on: disc(p, h, 10, CREAM)
            if s: disc(p, h, 7.5, css(patch.CSS[s]))
            else:
                p.setPen(Qt.PenStyle.NoPen)
                for k, x in enumerate(SIGNALS):
                    p.setBrush(css(patch.CSS[x]))
                    p.drawPie(R(h.x() - 7.5, h.y() - 7.5, 15, 15), k * 90 * 16, 90 * 16)
            disc(p, h, 3, rgb(0x0E0E0D))
            centered(p, (s or "auto").upper(), P(b.center().x(), b.y() + 32), 9, CREAM if on else alpha(CREAM, 0.6), True)

    def target(self, m):
        n = self.node_at(m)
        return Target(n, render.jack_at(m, n, self.frame_of(n))) if n else None

    def plug(self, a, ja, b, jb):
        """Branche un câble, ou dit pourquoi il ne se branche pas."""
        c = patch.cable(self.editor.map, a, ja, b, jb, self.signal)
        if isinstance(c, str): self.say(c); return False
        self.editor.perform("Brancher", lambda m: m.arrows.append(c))
        self.arrow = c.id
        return True

    # glisser

    def landing(self, id):
        """Où retombe une idée qu'on pose à la main : elle garde l'écart entre la souris et son bord."""
        n = self.layout_.get(id)
        q = n and self.layout_.get(n.parent)
        if not q: return None
        f = n.frame.translated(self.drag_point - self.grab)
        return f, Spot.of(f, q.frame)

    def ghost(self, p, n, f):
        p.fillPath(rounded(f, 6), ACCENT)
        r = render.part(n, f, "text")
        render.lay(n.idea, n.depth, n.idea.text).draw(p, r.x(), r.y(), DARK)

    def draw_drag(self, p, id):
        tops = self.editor.map.tops(self.editor.chosen)
        if self.floating:
            hooks = self.renderer().hooks()
            for i in tops:
                n, l = self.layout_.get(i.id), self.landing(i.id)
                if not n or not l: continue
                f, s = l
                n = n.__class__(n.idea.shallow(), n.parent, n.depth, -1 if s.left else 1, f)
                n.idea.spot = s
                q = self.layout_.get(n.parent)
                a, b, up = (hooks[i.id].tip, n.into(f), False) if i.id in hooks else render.ends(q, self.frame_of(q), n, f)
                render.cable(p, a, b, 4, ACCENT, SHINE, self.scale, up)
                self.ghost(p, n, f)
            return
        n, d = self.layout_.get(id), self.drop
        if not n: return
        g = n.__class__(n.idea, n.parent, min(max(n.depth, 1), 2), d.side if d else n.side, n.frame)
        w, h = render.size(n.idea, g.depth)
        f = R(self.drag_point.x() - (0 if g.side > 0 else w), self.drag_point.y() - h / 2, w, h)
        q = d and self.layout_.get(d.parent)
        if q:
            r = self.frame_of(q)
            render.cable(p, P(r.right() if d.side > 0 else r.left(), r.center().y()), g.into(f), 4, ACCENT, SHINE, self.scale)
            p.strokePath(rounded(inset(r, -4), 9), render.pen(ACCENT, 2 / self.scale, dash=(5, 4)))
        self.ghost(p, g, f)
        if len(tops) > 1:
            b = R(f.right() - 12, f.y() - 10, 24, 20)
            p.fillPath(rounded(b, 10), DARK)
            centered(p, str(len(tops)), b.center(), 11, CREAM, True)

    # plan réduit

    @property
    def overview(self):
        """En bas à droite, seulement quand la carte déborde de la fenêtre : (cadre, zone, échelle)."""
        b = self.layout_.bounds
        if self.display or self.editing or not self.layout_.nodes or self.width() <= 420 or self.height() <= 300 or inset(self.visible_map(), -4).contains(b): return None
        a = inset(b, -30)
        k = min(190 / a.width(), 130 / a.height())
        w, h = max(70, a.width() * k), max(50, a.height() * k)
        return R(self.width() - w - 16, self.height() - h - 16, w, h), a, k

    def draw_overview(self, p):
        o = self.overview
        if not o: return
        box, a, k = o
        def mini(r): return R(box.center().x() + (r.x() - a.center().x()) * k, box.center().y() + (r.y() - a.center().y()) * k, r.width() * k, r.height() * k)
        q = rounded(box, 5)
        p.save()
        p.fillPath(q, INK_BOX)
        p.setClipPath(q)
        for n in self.layout_.nodes:
            m = mini(self.frame_of(n))
            h = max(m.height(), 1.4)
            p.fillRect(R(m.x(), m.center().y() - h / 2, max(m.width(), 2), h), ACCENT if n.id == self.editor.selection else alpha(CREAM, 0.95 if n.depth < 2 else 0.5))
        p.setPen(QPen(ACCENT, 1.5))
        p.drawRect(mini(self.visible_map()).intersected(inset(box, 1)))
        p.restore()
        p.strokePath(q, QPen(EDGE, 1))

    def look_from_overview(self, v):
        o = self.overview
        if o: self.look(o[1].center() + (v - o[0].center()) / o[2], self.scale, False)

    # souris

    def node_at(self, m): return next((n for n in reversed(self.layout_.nodes) if inset(self.frame_of(n), -2).contains(m)), None)
    def knob_at(self, m):
        return next((n for n in self.layout_.nodes if n.depth > 0 and (n.hidden or n.id in (self.hovered, self.editor.selection)) and inset(render.knob(n, self.frame_of(n)), -3).contains(m)), None)
    def arrow_at(self, m):
        r = self.renderer()
        for a in reversed(self.editor.map.arrows):
            v = r.curve(a)
            if v and v.distance(m) < 8 / self.scale: return a.id
        return None

    def leaveEvent(self, e): self.hovered = None; self.update()

    def mousePressEvent(self, e): self._down(e, 1)
    def mouseDoubleClickEvent(self, e): self._down(e, 2)

    def _down(self, e, clicks):
        if e.button() == Qt.MouseButton.MiddleButton:
            self.press = "pan", e.position()
            return
        if e.button() != Qt.MouseButton.LeftButton: return
        v = e.position()
        m, mod, ed, lay = self.to_map(v), mods(e), self.editor, self.layout_
        self.commit()
        self.setFocus()
        self.press = ("none",)
        for s, b in self.picker:
            if b.contains(v): self.signal = s; self.update(); return
        if self.pill and self.pill.box.contains(v):
            if self.notice: self.notice = None
            elif self.linking: self.linking = None
            else: self.isolate(None)
            self.update()
            return
        n = self.node_at(m)
        if self.linking:
            a, self.linking = self.linking, None
            if n and n.id != a: self.link([a], n.id)
            self.update()
            return
        if self.overview and self.overview[0].contains(v): self.press = ("map",); self.look_from_overview(v); return
        s = lay.get(ed.selection)
        if s and s.idea.picture and mod == NONE and inset(render.grip(s, self.frame_of(s)), -3).contains(m): self.press = "grip", s.id, m.x(), s.idea.picture; return
        k = self.knob_at(m)
        if k and not (n and n.id == k.id):
            if k.hidden or k.id in lay.parents: self.toggle_fold(k.id)
            else: ed.select(k.id); self.add_child()
            return
        if not n:
            self.arrow = self.arrow_at(m)
            if self.arrow:
                if clicks == 2: self.edit_arrow(self.arrow)
            elif mod & SHIFT: self.press = "lasso", m
            else: self.press = "pan", v
            return
        self.arrow = None
        f, i = self.frame_of(n), n.idea
        j = render.jack_at(m, n, f) if mod in (NONE, ALT) else None
        if j and clicks < 2: self.press = "jack", n.id, j, v; ed.select(n.id); return
        if mod == ALT: self.press = "link", n.id, v; return
        if mod in (CTRL, SHIFT): ed.toggle(n.id); return
        # Cliquer dans un choix multiple le garde entier, au cas où on le glisse.
        if n.id in ed.others and clicks == 1: ed.choose([c for c in ed.chosen if c != n.id] + [n.id])
        elif n.id != ed.selection or clicks == 2: ed.select(n.id)
        g = render.gauge_at(m, n, f)
        if clicks == 2 and not g: self.edit(); return
        if clicks == 1 and i.canon and inset(render.part(n, f, "canon"), -2).contains(m): self.open_card(n.id); return
        if clicks == 1 and i.link and render.link_rect(n, f).contains(m): self.follow_link(i.link); return
        if g:
            # Deux clics rapides sur une jauge comptent pour deux crans.
            def turn(t):
                a = t.find(n.id).attributes
                a[g[0]] = Attribute(a[g[0]].name, Gauge.read(a[g[0]].value).moved(g[1]))
            ed.perform("Jauge", turn)
            return
        if clicks == 1 and i.sound:
            w = render.part(n, f, "wave")
            t = sound.track(w)
            if w.contains(m): self.listen(n.id, None if m.x() < t.x() else (m.x() - t.x()) / t.width()); return
        self.press = "node", n.id, v

    def listen(self, id, at=None):
        """Lance ou arrête le son d'une idée, éventuellement depuis un point de l'onde."""
        i = self.editor.map.find(id)
        if not i or not i.sound:
            if sound.player.idea: sound.player.stop()
            else: beep()
        elif not sound.player.toggle(i, self.home(), at): self.lost(id)

    def mouseMoveEvent(self, e):
        v = e.position()
        m, k = self.to_map(v), self.press[0]
        if e.buttons() == Qt.MouseButton.NoButton:
            # La pastille prolonge l'idée : la survoler ne la fait pas disparaître.
            h = self.knob_at(m) or self.node_at(m)
            h = h and h.id
            if self.linking: self.pointer = m; self.update()
            if h != self.hovered: self.hovered = h; self.update()
            return
        if k == "map": self.look_from_overview(v)
        elif k == "pan":
            self.setCursor(Qt.CursorShape.ClosedHandCursor)
            self.look(self.eye - (v - self.press[1]) / self.scale, self.scale, False)
            self.press = "pan", v
        elif k == "node":
            _, id, start = self.press
            if dist(v, start) <= 5 or id == self.editor.map.root.id: return
            self.lifted = {c.id for t in self.editor.map.tops(self.editor.chosen) for c in t.all()}
            self.grab, self.press = self.to_map(start), ("drag", id)
            self._drag(v, e)
        elif k == "drag": self._drag(v, e)
        elif k == "link":
            if self.linking or dist(v, self.press[2]) > 5: self.linking, self.pointer = self.press[1], m
        elif k == "jack":
            if self.plugging or dist(v, self.press[3]) > 4: self.plugging, self.pointer = self.press[1:3], m
        elif k == "lasso": self.lasso = R(self.press[1], m).normalized()
        elif k == "grip":
            _, id, x, pic = self.press
            w = float(round(min(1200, max(24, pic.width + m.x() - x))))
            def go(t): t.find(id).picture = Picture(pic.id, w, float(max(1, round(pic.height * w / pic.width))))
            self.editor.type(go)
        self.update()

    def _drag(self, v, e):
        p = self.drag_point = self.to_map(v)
        self.drop = self.layout_.drop(p, self.lifted, self.two_sided)
        # Lâchée sur une idée, elle s'y range toujours. Loin de tout, ou en pose libre, elle reste où elle est.
        over = any(n.id not in self.lifted and n.frame.contains(p) for n in self.layout_.nodes)
        self.floating = not over and (self.loose or bool(e.modifiers() & SHIFT) or self.drop is None)
        if self.floating: self.drop = None
        edge, push = 28, 12 / self.scale
        d = P(-push if v.x() < edge else push if v.x() > self.width() - edge else 0, -push if v.y() < edge else push if v.y() > self.height() - edge else 0)
        if not d.isNull(): self.look(self.eye + d, self.scale, False)
        self.update()

    def mouseReleaseEvent(self, e):
        self.unsetCursor()
        ed, m, k = self.editor, self.to_map(e.position()), self.press[0]
        if k == "drag":
            ids = [i.id for i in ed.map.tops(ed.chosen)]
            if self.floating:
                spots = [(i, self.landing(i)[1]) for i in ids if self.landing(i)]
                def put(t):
                    for i, s in spots:
                        c = t.find(i)
                        c.spot = s
                        if c.side is not None: c.side = -1 if s.left else 1
                if spots: ed.perform("Poser les idées" if len(spots) > 1 else "Poser l'idée", put)
            elif self.drop:
                d = self.drop
                # Sans repère, chacune va au bout ; avec, elles s'insèrent dans l'ordre juste avant lui.
                ed.perform("Déplacer les branches" if len(ids) > 1 else "Déplacer la branche", lambda t: t.move_all(ids, d.parent, d.before, d.side))
        elif k == "node":
            if ed.others: ed.select(self.press[1])
        elif k == "link" and self.linking:
            self.linking, n = None, self.node_at(m)
            if n and n.id != self.press[1]: self.link([self.press[1]], n.id)
        elif k == "jack" and self.plugging:
            (id, j), t = self.plugging, self.target(m)
            self.plugging = None
            if t and (t.node.id != id or t.jack != j): self.plug(id, j, t.node.id, t.jack)
        elif k == "lasso" and self.lasso is not None:
            ids = [n.id for n in self.layout_.nodes if self.frame_of(n).intersects(self.lasso)]
            ed.choose(ids)
        elif k == "grip": ed.end_typing("Redimensionner l'image")
        self.press, self.lifted, self.drop, self.lasso, self.floating = ("none",), set(), None, None, False
        self.update()

    def contextMenuEvent(self, e):
        self.commit()
        self.setFocus()
        m = self.to_map(P(e.pos()))
        n = self.node_at(m)
        if n:
            if n.id not in self.editor.chosen: self.editor.select(n.id)
            menu = self.context_menu()
        else:
            self.arrow = self.arrow_at(m)
            menu = self.arrow_menu() if self.arrow else None
        if menu: menu.popup(e.globalPos())

    # flèches et liens

    def link(self, frm, to):
        if self._patching:
            for f in frm:
                if f != to: self.plug(f, None, to, None)
            return
        new = [Arrow(f, to) for f in frm if f != to and not any(a.frm == f and a.to == to for a in self.editor.map.arrows)]
        if not new: return
        self.editor.perform("Relier", lambda m: m.arrows.extend(new))
        self.arrow = new[-1].id

    def start_link(self):
        """Deux idées choisies ou plus : la première pointe vers les autres. Une seule : on clique l'arrivée."""
        self.editor.finish_typing()
        c = self.editor.chosen
        if len(c) > 1:
            for t in c[1:]: self.link([c[0]], t)
            return
        self.linking, n = None if self.linking else self.editor.selection, self.layout_.get(self.editor.selection)
        if n: self.pointer = P(self.frame_of(n).right() + 60, self.frame_of(n).center().y() - 40)
        self.update()

    def follow_link(self, s):
        if not s.startswith("#"): open_link(s); return
        id = valid_id(s[1:])
        if id and self.editor.map.find(id): self.go(id)
        else: beep()

    def go(self, id):
        """Va à une idée, en ouvrant ce qui la cache."""
        if self.focus and not self.layout_.get(id): self.isolate(None)
        if self.layout_.get(id): self.editor.select(id)
        else: self.editor.perform("Déplier", lambda m: m.reveal(id), id)

    # clavier

    def keyPressEvent(self, e):
        k, mod, ed = e.key(), mods(e), self.editor
        ways = {K.Key_Left: "left", K.Key_Right: "right", K.Key_Up: "up", K.Key_Down: "down"}
        if k == K.Key_Tab and mod == NONE: self.add_child()
        elif k in (K.Key_Return, K.Key_Enter):
            if mod == CTRL: self.edit()
            elif mod in (NONE, SHIFT): self.add_sibling(mod == NONE)
        elif k == K.Key_Space and mod == NONE: self.toggle_fold(ed.selection)
        elif k == K.Key_Space and mod == SHIFT: self.listen(ed.selection)
        elif k in (K.Key_Backspace, K.Key_Delete):
            if mod == NONE: self.delete()
        elif k == K.Key_F2: self.edit()
        elif k == K.Key_Escape:
            if self.linking: self.linking = None; self.update()
            elif self._hits is not None or self._filter is not None: self.writing()
            elif ed.others: ed.select(ed.selection)
            elif self.focus: self.isolate(None)
        elif k == K.Key_Home:
            if self.layout_.nodes: ed.select(self.layout_.nodes[0].id)
        elif k in ways and mod == NONE:
            n, d = self.layout_.get(ed.selection), ways[k]
            if n and n.hidden and d == ("right" if n.side > 0 else "left"): self.toggle_fold(n.id); return
            t = self.layout_.neighbour(ed.selection, d)
            if t: ed.select(t)
        elif k in (K.Key_Up, K.Key_Down) and mod == SHIFT:
            t, c = self.layout_.neighbour(ed.selection, ways[k]), ed.chosen
            # Revenir sur ses pas retire la dernière.
            if t: ed.choose(c[:-1] if len(c) > 1 and c[-2] == t else [x for x in c if x != t] + [t])
        # Écrire remplace le texte de l'idée choisie.
        elif e.text() and e.text().isprintable() and not mod & (CTRL | M.MetaModifier): self._write(e.text())
        else: super().keyPressEvent(e)

    def _write(self, text):
        self.edit()
        if self.field:
            self.field.selectAll()
            self.field.insertPlainText(text)

    def inputMethodEvent(self, e):
        """Un accent composé (touche morte, ibus) ouvre aussi la saisie."""
        if e.commitString(): self._write(e.commitString())
    def inputMethodQuery(self, q):
        if q == Qt.InputMethodQuery.ImEnabled: return True
        if q == Qt.InputMethodQuery.ImCursorRectangle:
            n = self.layout_.get(self.editor.selection)
            if n: return self.to_view(self.frame_of(n)).toRect()
        return super().inputMethodQuery(q)

    def toggle_fold(self, id):
        i = self.editor.map.find(id)
        if id != self.editor.map.root.id and i and i.children: self.editor.set("Déplier" if i.folded else "Replier", id, folded=not i.folded)

    # écrire

    def add_child(self): self._add(self.editor.selection)

    def add_sibling(self, after=True):
        self.editor.finish_typing()
        id = self.editor.selection
        p = self.editor.map.parent(id)
        if id == self.focus or not p: self.add_child(); return
        n = next(n for n, k in enumerate(p.children) if k.id == id)
        self._add(p.id, n + 1 if after else n, p.children[n].side, id)

    def summarize(self):
        """Réunit les idées choisies sous une accolade, et ouvre la saisie du résumé."""
        self.editor.finish_typing()
        m, ids = self.editor.map, self.editor.chosen
        g = None if self.focus in ids or m.root.id in ids else m.gatherable(ids)
        if not g: self.say("Une accolade réunit des idées voisines, du même parent et du même côté"); return
        self._add(g[0].id, None, m.find(g[1][-1]).side, gathers=g[1])

    def _add(self, parent, at=None, side=None, beside=None, gathers=()):
        self.editor.finish_typing()
        self.writing()
        new = Idea(gathers=list(gathers))
        self.editor.begin_typing()
        self.fresh = True
        def go(m):
            m.insert(new, parent, at, side)
            # Une sœur écrite à la suite d'une idée réunie rejoint la même accolade.
            for k in m.find(parent).children if beside else ():
                if beside in k.gathers: k.gathers = k.gathers + [new.id]
            m.tidy()
        self.editor.type(go, new.id)
        self._open_field(new.id)

    def edit(self):
        self.editor.finish_typing()
        self.writing()
        if not self.layout_.get(self.editor.selection): return
        if self.editor.others: self.editor.select(self.editor.selection)
        self.editor.begin_typing()
        self.fresh = False
        self._open_field(self.editor.selection)

    def _open_field(self, id):
        n = self.layout_.get(id)
        if not n: return
        self.editing, f = id, Field(self, self._field_key, self.commit)
        f.setPlainText(n.idea.text)
        # Le même pas de ligne que le dessin, quelle que soit l'échelle.
        natural = metrics(render.is_bold(n.idea, n.depth))[1] * render.font_size(n.idea, n.depth)
        b = QTextBlockFormat()
        b.setLineHeight(100 * (natural + 2) / natural, QTextBlockFormat.LineHeightTypes.ProportionalHeight.value)
        c = QTextCursor(f.document())
        c.select(QTextCursor.SelectionType.Document)
        c.setBlockFormat(b)
        f.document().clearUndoRedoStacks()
        f.moveCursor(QTextCursor.MoveOperation.End)
        f.textChanged.connect(self._typed)
        self.field = f
        self.style_field()
        f.show()
        f.setFocus()
        self.follow()
        if (self.goal[1] if self.goal else self.scale) < 0.7: self.look(n.frame.center(), 1)
        self.update()

    def style_field(self):
        n = self.field and self.layout_.get(self.editing)
        if not n: return
        f, i = self.field, n.idea
        t = QFont(mono(100, render.is_bold(i, n.depth), bool(i.look.italic)))
        t.setPointSizeF(max(1, render.font_size(i, n.depth) * self.scale * 72 / f.logicalDpiY()))
        f.setFont(t)
        q = f.palette()
        q.setColor(QPalette.ColorRole.Text, render.ink(n, self.pal))
        q.setColor(QPalette.ColorRole.Highlight, alpha(ACCENT, 0.45))
        q.setColor(QPalette.ColorRole.HighlightedText, render.ink(n, self.pal))
        f.setPalette(q)
        f.setCursorWidth(max(1, round(1.5 * self.scale)))
        self._field_scale = self.scale
        self.place_field()

    def place_field(self):
        n = self.field and self.layout_.get(self.editing)
        if not n: return
        if self._field_scale != self.scale: self.style_field(); return
        t = self.to_view(render.part(n, self.frame_of(n), "text"))
        # Largeur maximale fixe : les retours à la ligne tombent comme dans le dessin.
        self.field.setGeometry(round(t.x()), round(t.y()), math.ceil(render.style(n.depth).width * self.scale) + 1, math.ceil(t.height()) + 8)
        self.field.verticalScrollBar().setValue(0)

    def _field_key(self, e):
        k, mod = e.key(), mods(e)
        if k in (K.Key_Return, K.Key_Enter):
            if mod & (SHIFT | ALT): self.field.insertPlainText("\n")
            else: self.commit()
        elif k in (K.Key_Tab, K.Key_Backtab):
            self.commit()
            if mod == NONE: self.add_child()
        elif k == K.Key_Escape: self.cancel()
        else: return False
        return True

    def _typed(self):
        if not self.field: return
        s, id = self.field.toPlainText(), self.editing
        i = self.editor.map.find(id)
        if not i or i.text == s: return
        def go(m): m.find(id).text = s
        self.editor.type(go)
        self.follow()

    # Les frappes d'abord ; quand il n'y en a plus, la carte. Une idée neuve encore vide s'en va simplement.
    @property
    def field_undo(self): return bool(self.field) and (self.field.document().isUndoAvailable() or self.fresh)
    @property
    def field_redo(self): return bool(self.field) and self.field.document().isRedoAvailable()
    def undo(self):
        if self.field:
            if self.field.document().isUndoAvailable(): self.field.undo(); return
            if self.fresh and not self.field.toPlainText(): self.cancel(); return
            self.commit()
        self.editor.undo()
    def redo(self):
        if self.field:
            if self.field_redo: self.field.redo(); return
            self.commit()
        self.editor.redo()

    def commit(self): self._close(True)
    def cancel(self): self._close(False)
    def _close(self, keep):
        """Range la saisie. Une idée neuve laissée vide disparaît sans laisser de trace."""
        if not self.field: return
        f, id, fresh, s = self.field, self.editing, self.fresh, self.field.toPlainText().strip()
        self.field, self.editing, self.fresh = None, None, False
        if f.hasFocus(): self.setFocus()
        f.hide()
        f.deleteLater()
        keep = keep and not (fresh and not s)
        i = self.editor.map.find(id)
        if keep and i and i.text != s:
            def go(m): m.find(id).text = s
            self.editor.type(go)
        self.editor.end_typing("Ajouter une idée" if fresh else "Écrire", keep)
        self.update()

    # presse-papiers

    def copy(self):
        # Les branches choisies ; le centre seul se copie en entier.
        l, d = self.editor.map.tops(self.editor.chosen) or [self.editor.current], QMimeData()
        d.setData(MIME, self.editor.map.clip(l).dump())
        d.setText("\n".join(formats.plain(i) for i in l))
        QApplication.clipboard().setMimeData(d)
    def cut(self): self.copy(); self.delete()
    def paste(self):
        if not self.take(QApplication.clipboard().mimeData(), self.editor.selection): beep()
    def select_all(self): self.editor.choose([n.id for n in self.layout_.nodes if n.id != self.editor.selection] + [self.editor.selection])

    def take(self, d, into):
        """Range dans `into` ce que porte un presse-papiers : branches, fichiers, texte, image, adresse."""
        clip, files = None, [u.toLocalFile() for u in d.urls() if u.isLocalFile()]
        if d.hasFormat(MIME):
            try: clip = Clip.load(bytes(d.data(MIME))).fresh()
            except (ValueError, KeyError, TypeError): pass
        if clip: pass
        elif files:
            clip = clip_files(files)
            if self._attach(clip, into): return True
        elif d.hasText() and d.text().strip():
            clip = Clip(formats.outline(d.text()))
            i = clip.ideas[0] if len(clip.ideas) == 1 and not clip.ideas[0].children else None
            u = QUrl(i.text) if i else QUrl()
            if u.scheme().lower() in ("http", "https") and u.host(): i.link, i.text = i.text, u.host() + (u.path() if len(u.path()) > 1 else "")
        elif d.hasImage() or d.hasFormat("image/png"):
            got = pictures.prepare(bytes(d.data("image/png")) or pictures.encode(d.imageData()))
            if got: clip = Clip([Idea(picture=got[0])], {got[0].id: got[1]})
        if not clip or not clip.ideas: return False
        i = clip.ideas[0]
        # Une image seule habille l'idée choisie si elle n'en a pas encore.
        if len(clip.ideas) == 1 and i.picture and not (i.children or i.link or i.text) and not self.editor.map.find(into).picture: self._dress(clip, into)
        else: self.editor.perform("Coller", lambda m: m.paste(clip, into), i.id)
        return True

    def _dress(self, clip, into):
        def go(m):
            m.images = {**clip.images, **m.images}
            m.find(into).picture = clip.ideas[0].picture
        self.editor.perform("Ajouter une image", go)

    def insert_files(self, files):
        c, into = clip_files(files), self.editor.selection
        if not c.ideas or self._attach(c, into): return
        if len(c.ideas) == 1 and c.ideas[0].picture: self._dress(c, into)
        else: self.editor.perform("Ajouter des fichiers", lambda m: m.paste(c, into), c.ideas[0].id)

    def _attach(self, c, id):
        """Un son seul s'accroche à l'idée si elle n'en a pas encore."""
        i = self.editor.map.find(id)
        if len(c.ideas) != 1 or not c.ideas[0].sound or not i or i.sound: return False
        def go(m):
            t = m.find(id)
            t.sound, t.text = c.ideas[0].sound, t.text or c.ideas[0].text
        self.editor.perform("Ajouter un son", go, id)
        return True

    def dragEnterEvent(self, e):
        if e.mimeData().hasUrls() or e.mimeData().hasText() or e.mimeData().hasImage(): e.acceptProposedAction()
    def dragMoveEvent(self, e):
        n = self.node_at(self.to_map(e.position()))
        if self.hovered != (n and n.id): self.hovered = n and n.id; self.update()
        e.acceptProposedAction()
    def dropEvent(self, e):
        self.editor.finish_typing()
        n = self.node_at(self.to_map(e.position()))
        if self.take(e.mimeData(), n.id if n else self.editor.selection):
            e.setDropAction(Qt.DropAction.CopyAction)
            e.accept()

    def delete(self):
        ed = self.editor
        if self._arrow:
            a = self._arrow
            def cut(m): m.arrows = [x for x in m.arrows if x.id != a]
            ed.perform("Supprimer la flèche", cut)
            return
        gone = [i.id for i in ed.map.tops(ed.chosen) if i.id != self.focus]
        p = ed.map.parent(gone[-1]) if gone else None
        if not p: beep(); return
        me = ed.map.find(gone[-1])
        # Ensuite : la sœur du dessous, sinon celle du dessus, sinon le parent.
        kin = [k.id for k in p.children if p.id != ed.map.root.id or not ed.map.two_sided or k.side == me.side]
        k = kin.index(me.id)
        after = kin[k + 1] if k + 1 < len(kin) else next((x for x in reversed(kin[:k]) if x not in gone), p.id)
        def go(m):
            for g in gone: m.root.remove(g)
        ed.perform("Supprimer", go, after)


def clip_files(files):
    """Une image devient image, un autre fichier devient un lien vers lui."""
    c = Clip([])
    for f in files:
        name, got = os.path.basename(f), pictures.load(f)
        s = None if got else sound.load(f)
        if got: c.ideas.append(Idea(picture=got[0])); c.images[got[0].id] = got[1]
        elif s: c.ideas.append(Idea(os.path.splitext(name)[0], sound=s))
        else: c.ideas.append(Idea(name, link=QUrl.fromLocalFile(f).toString(QUrl.ComponentFormattingOption.FullyEncoded)))
    return c

def open_link(s):
    """Adresses web et courrier seulement ; un fichier est montré dans le gestionnaire de fichiers, jamais lancé."""
    u = QUrl(s)
    k = u.scheme().lower()
    if not k and "." in s and not s.startswith("/"): u, k = QUrl("https://" + s), "https"
    if k in ("http", "https", "mailto"): QDesktopServices.openUrl(u)
    elif k in ("", "file") and os.path.exists(u.path() or s): show_file(u.path() or s)
    else: beep()

def show_file(path):
    m = QDBusMessage.createMethodCall("org.freedesktop.FileManager1", "/org/freedesktop/FileManager1", "org.freedesktop.FileManager1", "ShowItems")
    m.setArguments([[QUrl.fromLocalFile(path).toString(QUrl.ComponentFormattingOption.FullyEncoded)], ""])
    if QDBusConnection.sessionBus().call(m, timeout=3000).type() == QDBusMessage.MessageType.ErrorMessage: QDesktopServices.openUrl(QUrl.fromLocalFile(os.path.dirname(path)))
