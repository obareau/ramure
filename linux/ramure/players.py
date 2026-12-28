"""La fenêtre des joueurs : la même carte, sans rien de ce que le MJ garde pour lui. On la pose sur le second écran."""
from PyQt6.QtCore import QRectF as R, Qt
from PyQt6.QtGui import QGuiApplication, QPainter
from PyQt6.QtWidgets import QWidget

from . import pictures, render
from .canvas import Canvas
from .deck import Tray
from .editor import Editor, nothing
from .panels import HINTS
from .theme import ACCENT, DAY, NIGHT, block, rgb


class Drape(QWidget):
    """Rideau : l'écran ne montre plus rien, le temps de préparer la suite."""
    def paintEvent(self, _):
        p, w, h = QPainter(self), self.width(), self.height()
        p.fillRect(self.rect(), rgb(0x0E0E0D))
        b = max(24, h / 14)
        for y in (0, h - b): render.weave(p, "rideau", R(0, y, w, b), ACCENT, max(3, round(b / 9)))


class Big(QWidget):
    """Une idée en grand."""
    def __init__(self, parent):
        super().__init__(parent)
        self.idea, self.images, self.night = None, {}, False
    def put(self, i, images, night):
        self.idea, self.images, self.night = i, images, night
        self.setAccessibleName(i.text if i else "")
        self.update()
    def paintEvent(self, _):
        i, w, h = self.idea, self.width(), self.height()
        if not i: return
        p, pal, z = QPainter(self), NIGHT if self.night else DAY, min(w / 1000, h / 650)
        p.setRenderHints(HINTS)
        pad, inner, room = 40 * z, w - 80 * z, h - 96 * z
        render.paper(p, R(self.rect()), pal, 1)
        render.weave(p, i.text, R(0, h - 16 * z, w, 16 * z), ACCENT, max(2, round(4 * z)))
        img = pictures.image(i.picture.id, self.images) if i.picture else None
        size, most = (76 if img is None else 34) * z, room * (0.7 if img is None else 0.22)
        def big(): return block(i.text, size, True, width=inner, align=1)
        while size > 12 and i.text and big().h > most: size -= 2
        a, b = big(), block(i.detail, max(12, 22 * z), width=inner, align=1)
        h1, h2, gap = a.h if i.text else 0, min(b.h, room * 0.25) if i.detail else 0, 14 * z if i.detail else 0
        if img is not None:
            box = R(pad, pad, inner, max(10, room - h1 - h2 - gap - (18 * z if h1 else 0)))
            k = min(box.width() / img.width(), box.height() / img.height())
            s, t = img.width() * k, img.height() * k
            p.drawImage(R(box.center().x() - s / 2, box.center().y() - t / 2, s, t), img)
            y = box.bottom() + 18 * z
        else: y = pad + (room - h1 - h2 - gap) / 2
        if i.text: a.draw(p, pad, y, pal.ink)
        if i.detail: b.draw(p, pad, y + h1 + gap, pal.ink, h2)


class Cover(QWidget):
    """Rien ne se clique chez les joueurs : on regarde, on peut déplacer et zoomer."""
    def __init__(self, parent, canvas):
        super().__init__(parent)
        self.canvas = canvas
        self.setToolTip("Double-clic ou F : plein écran")
    def wheelEvent(self, e): self.canvas.wheelEvent(e)
    def event(self, e):
        if e.type() == e.Type.NativeGesture: return self.canvas.event(e)
        return super().event(e)
    def mousePressEvent(self, e): e.accept()
    def mouseDoubleClickEvent(self, _): self.window().full()


class Players(QWidget):
    def __init__(self, beside=None):
        super().__init__()
        self.setWindowTitle("Vue des joueurs")
        self.setMinimumSize(400, 300)
        self.resize(1000, 650)
        # Sans prendre le clavier au MJ.
        self.setAttribute(Qt.WidgetAttribute.WA_ShowWithoutActivating)
        self.shown, self.closed = None, nothing
        self.mirror = Editor()
        self.canvas = Canvas(self.mirror)
        self.canvas.setParent(self)
        self.canvas.display = True
        self.canvas.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self.mirror.changed = self.canvas.reload
        self.big, self.cover, self.tray, self.drape = Big(self), Cover(self, self.canvas), Tray(self), Drape(self)
        self.big.hide()
        self.drape.hide()
        # Un second écran est sans doute celui des joueurs.
        here = beside.screen() if beside else None
        other = next((s for s in QGuiApplication.screens() if s is not here), None) if here else None
        if other:
            self.setScreen(other)
            g = other.availableGeometry()
            self.move(g.center().x() - 500, g.center().y() - 325)

    def resizeEvent(self, _):
        for w in (self.canvas, self.big, self.cover, self.drape): w.setGeometry(self.rect())
        # On lit le dé du bout de la table.
        k = max(1, min(self.width() / 1000, self.height() / 650) * 1.4)
        w, h = int(Tray.SIZE.width() * k), int(Tray.SIZE.height() * k)
        self.tray.setGeometry((self.width() - w) // 2, int(self.height() - h - 30 * k), w, h)
    def full(self): self.showNormal() if self.isFullScreen() else self.showFullScreen()
    def keyPressEvent(self, e):
        if e.key() in (Qt.Key.Key_F, Qt.Key.Key_F11) or (e.key() == Qt.Key.Key_Escape and self.isFullScreen()): self.full()
        else: super().keyPressEvent(e)
    def closeEvent(self, e):
        self.tray.close()
        self.closed()
        super().closeEvent(e)

    @property
    def curtain(self): return not self.drape.isHidden()
    @curtain.setter
    def curtain(self, v): self.drape.setVisible(v); self.drape.raise_()
    def roll(self, t, name):
        """Un lancer fait devant tout le monde. `name` est vide quand l'idée tirée est voilée."""
        self.tray.roll(t, name)
        if self.curtain: self.drape.raise_()

    def follow(self, m, night):
        m = m.for_players()
        self.canvas.night = night
        if m != self.mirror.map: self.mirror.load(m); self.canvas.fit()
        self.show_idea(self.shown)
    def show_idea(self, id):
        """Montre une idée en grand, ou revient à la carte. Une idée voilée n'existe pas ici."""
        i = self.mirror.map.find(id) if id else None
        self.shown = i and i.id
        self.big.put(i, self.mirror.map.images, self.canvas.night)
        self.big.setVisible(bool(i))
