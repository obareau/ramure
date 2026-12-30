"""Saisie éclair : un boîtier qui surgit par-dessus tout, prend une idée, et la range dans une carte."""
import subprocess
from collections import namedtuple

from PyQt6.QtCore import QEvent, QPointF as P, QRectF as R, QUrl, Qt
from PyQt6.QtGui import QCursor, QGuiApplication, QPainter, QPen
from PyQt6.QtWidgets import QApplication, QFrame, QTextEdit, QWidget

from . import render
from .model import Idea, MindMap, flat
from .panels import HINTS
from .system import WINDOWS
from .theme import ACCENT, CREAM, DARK, NIGHT, SHINE, alpha, block, mono, rgb, rounded, write

# Où l'idée peut aller. `editor` vide : une carte neuve.
Slot = namedtuple("Slot", "editor parent map branch")


class Pen(QTextEdit):
    def __init__(self, parent, on_key):
        super().__init__(parent)
        self.on_key = on_key
        self.setAcceptRichText(False)
        self.setFrameShape(QFrame.Shape.NoFrame)
        self.setFont(mono(15, True))
        self.document().setDocumentMargin(0)
        self.setStyleSheet("QTextEdit{background:transparent;color:#171512;selection-background-color:#FBC49A;selection-color:#171512}")
        self.viewport().setAutoFillBackground(False)
        self.setHorizontalScrollBarPolicy(Qt.ScrollBarPolicy.ScrollBarAlwaysOff)
        self.setVerticalScrollBarPolicy(Qt.ScrollBarPolicy.ScrollBarAlwaysOff)
        self.setAccessibleName("Idée à noter")
    def event(self, e):
        if e.type() == QEvent.Type.KeyPress and e.key() in (Qt.Key.Key_Tab, Qt.Key.Key_Backtab): self.on_key(e); return True
        return super().event(e)
    def keyPressEvent(self, e):
        if not self.on_key(e): super().keyPressEvent(e)


class Flash(QWidget):
    WIDTH, FOOT = 620, 46
    def __init__(self, editors, fresh, done=lambda: None):
        """`editors` : les cartes ouvertes, la plus récente d'abord. `fresh` ouvre une carte neuve quand il n'y en a aucune."""
        super().__init__(None, Qt.WindowType.Dialog | Qt.WindowType.FramelessWindowHint | Qt.WindowType.WindowStaysOnTopHint)
        self.editors, self.fresh, self.done, self.slots, self.at, self.seen = editors, fresh, done, [], 0, False
        self.setWindowTitle("Saisie éclair")
        self.setAttribute(Qt.WidgetAttribute.WA_TranslucentBackground)
        self.field = Pen(self, self._key)
        self.field.textChanged.connect(self.fit)
        self.aim()
        self.fit()

    def toggle(self): self.close() if self.isVisible() else self.open()
    def open(self):
        self.aim()
        self.fit()
        s = QGuiApplication.screenAt(QCursor.pos()) or QGuiApplication.primaryScreen()
        g, self.seen = s.availableGeometry(), False
        # Sous Wayland, c'est le bureau qui place la fenêtre.
        self.move(g.center().x() - self.WIDTH // 2, g.y() + int(g.height() * 0.22))
        self.show()
        self.raise_()
        self.activateWindow()
        self.field.setFocus()
        self.field.selectAll()
    def closeEvent(self, e): super().closeEvent(e); self.done()
    def changeEvent(self, e):
        # Ce qui est écrit reste là jusqu'à la prochaine ouverture.
        if e.type() == QEvent.Type.ActivationChange:
            if self.isActiveWindow(): self.seen = True
            elif self.seen and self.isVisible() and not QApplication.activePopupWidget(): self.close()
        super().changeEvent(e)

    def aim(self):
        """La branche « À ranger » de la carte du dessus d'abord, puis l'idée qui y est choisie, puis les autres cartes."""
        self.slots, self.at = [], 0
        for n, (e, name) in enumerate(self.editors()):
            self.slots.append(Slot(e, None, name, MindMap.INBOX))
            i = e.current
            if n == 0 and i.id not in (e.map.root.id, e.map.inbox) and i.text: self.slots.append(Slot(e, i.id, name, f"sous « {flat(i.text)[:28]} »"))
        if not self.slots: self.slots = [Slot(None, None, "une carte neuve", MindMap.INBOX)]
        self._tell()
    def next(self): self.at = (self.at + 1) % len(self.slots); self._tell()
    def _tell(self):
        s = self.slots[self.at]
        self.field.setAccessibleDescription(f"Ira dans {s.map}, {s.branch}. Retour range l'idée.")
        self.update()

    def send(self):
        """Range l'idée. Rend faux s'il n'y a rien à ranger."""
        t, s = self.field.toPlainText().strip(), self.slots[self.at]
        if not t: return False
        i, u = Idea(t), QUrl(t)
        # Une adresse seule devient un lien, comme au collage dans la carte.
        if len(t.split()) == 1 and u.scheme().lower() in ("http", "https") and u.host(): i.link, i.text = t, u.host() + (u.path() if len(u.path()) > 1 else "")
        if s.editor: s.editor.perform("Noter une idée", lambda m: m.capture(i, s.parent))
        else:
            m = MindMap(Idea("En vrac"))
            m.capture(i)
            self.fresh(m)
        self.field.clear()
        return True

    def _key(self, e):
        k, K, M = e.key(), Qt.Key, Qt.KeyboardModifier
        if k in (K.Key_Return, K.Key_Enter):
            if e.modifiers() & (M.ShiftModifier | M.AltModifier): self.field.insertPlainText("\n")
            elif self.send(): self.close()
            else: QApplication.beep()
        elif k in (K.Key_Tab, K.Key_Backtab): self.next()
        elif k == K.Key_Escape: self.close()
        else: return False
        return True

    def fit(self):
        """Le boîtier grandit avec le texte, jusqu'à huit lignes."""
        w = self.WIDTH - 116
        self.field.document().setTextWidth(w)
        h = int(min(160, max(20, self.field.document().size().height() + 1)))
        self.setFixedSize(self.WIDTH, h + 42 + self.FOOT)
        self.field.setGeometry(84, 30, w, h)
        self.update()

    def paintEvent(self, _):
        p, w, h = QPainter(self), self.width(), self.height()
        p.setRenderHints(HINTS)
        text, s = self.field.toPlainText(), self.slots[self.at]
        body, k = rounded(R(1, 1, w - 2, h - 2), 11), R(58, 18, w - 76, h - 18 - self.FOOT)
        p.fillPath(body, rgb(0x141311))
        p.save()
        p.setClipPath(body)
        render.paper(p, R(self.rect()), NIGHT, 1)
        # L'idée attend au bout de son câble.
        render.cable(p, P(0, h - self.FOOT + 6), P(k.x() - 10, k.center().y()), 5, ACCENT, SHINE, 1)
        p.restore()
        p.fillRect(R(k.x() - 11, k.center().y() - 5, 11, 10), ACCENT)
        box = rounded(k, 6)
        p.fillPath(box, rgb(0xEDE8DD))
        p.save()
        p.setClipPath(box)
        # La trame est celle qu'aura la branche : elle change à chaque lettre.
        render.weave(p, text, R(k.x(), k.y(), 14, k.height()), ACCENT)
        p.restore()
        if not text: write(p, "Une idée…", k.x() + 26, k.y() + 12, 15, alpha(DARK, 0.35), True)
        y, keys = h - self.FOOT + 14, ("Tab : ailleurs   " if len(self.slots) > 1 else "") + "Retour : ranger   Échap : plus tard"
        kw = block(keys, 9.5).w
        write(p, keys, w - 18 - kw, y + 2, 9.5, alpha(CREAM, 0.55))
        room = max(40, w - 36 - kw - k.x())
        x = write(p, f"→ {s.branch}  ", k.x(), y, 11, ACCENT, True, room)
        if room - x > 20: write(p, s.map, k.x() + x, y, 11, alpha(CREAM, 0.8), False, room - x)
        p.strokePath(body, QPen(rgb(0x4A453E), 1.5))


# Le raccourci qui marche partout. Sous Wayland une app ne peut pas l'écouter elle-même : c'est le bureau GNOME qui lance « ramure --eclair ».

SCHEMA = "org.gnome.settings-daemon.plugins.media-keys"
PLACE = "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/ramure/"
COMBOS = [("Ctrl+Alt+I", "<Control><Alt>i"), ("Ctrl+Alt+Espace", "<Control><Alt>space"), ("Super+Alt+I", "<Super><Alt>i")]

def _gs(*a):
    r = subprocess.run(["gsettings", *a], capture_output=True, text=True, timeout=10)
    if r.returncode: raise OSError(r.stderr.strip())
    return r.stdout.strip()
def _list():
    import ast
    s = _gs("get", SCHEMA, "custom-keybindings")
    return [] if s.startswith("@as") else ast.literal_eval(s)

def hotkey():
    """Le raccourci posé dans GNOME, « » s'il n'y en a pas, None si ce bureau n'en gère pas."""
    try: return _gs("get", f"{SCHEMA}.custom-keybinding:{PLACE}", "binding").strip("'") if PLACE in _list() else ""
    except (OSError, ValueError, SyntaxError, subprocess.SubprocessError): return None

def set_hotkey(binding, command="ramure --eclair"):
    """Ne touche qu'à l'entrée de Ramure ; les autres raccourcis restent comme ils sont."""
    try:
        others = [p for p in _list() if p != PLACE]
        if binding:
            for k, v in (("name", "Ramure : saisie éclair"), ("command", command), ("binding", binding)): _gs("set", f"{SCHEMA}.custom-keybinding:{PLACE}", k, v)
        elif len(others) == len(_list()): return True
        _gs("set", SCHEMA, "custom-keybindings", str(others + [PLACE] if binding else others))
        return True
    except (OSError, ValueError, SyntaxError, subprocess.SubprocessError): return False

if WINDOWS: from .veille import COMBOS, ensure, hotkey, set_hotkey  # noqa: E402, F401, F811
