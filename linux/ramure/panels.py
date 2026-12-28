"""La façade : touches, afficheur, recherche. Et la fiche de l'idée choisie."""
from PyQt6.QtCore import QEvent, QPointF as P, QRectF as R, QSize, Qt, pyqtSignal
from PyQt6.QtGui import QKeySequence, QLinearGradient, QPainter, QPen, QTextBlockFormat, QTextCursor
from PyQt6.QtWidgets import QAbstractButton, QFrame, QLineEdit, QTextEdit, QWidget

from . import stamps
from .model import Attribute, lines
from .rundown import clock, parse
from .theme import ACCENT, CREAM, DARK, PANEL, WHITE, alpha, block, inset, mono, rgb, rounded, write

HINTS = QPainter.RenderHint.Antialiasing | QPainter.RenderHint.TextAntialiasing | QPainter.RenderHint.SmoothPixmapTransform

def pour(p, r, a, b):
    g = QLinearGradient(r.topLeft(), r.bottomLeft())
    g.setColorAt(0, rgb(a))
    g.setColorAt(1, rgb(b))
    if isinstance(r, R): p.fillRect(r, g)
    return g


class KeyCap(QAbstractButton):
    """Touche de machine : un capuchon qui s'enfonce, orange quand la fonction est active."""
    def __init__(self, symbol, label, hint, act):
        super().__init__()
        self.symbol, self.label, self._lit = symbol, label, False
        self.setToolTip(hint)
        self.setAccessibleName(label.capitalize())
        self.setAccessibleDescription(hint)
        # Le clavier reste à la carte.
        self.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self.clicked.connect(lambda: act())
        self.setFixedSize(self.sizeHint())
    @property
    def lit(self): return self._lit
    @lit.setter
    def lit(self, v):
        if bool(v) != self._lit: self._lit = bool(v); self.update()
    def sizeHint(self): return QSize(int(max(38, block(self.label, 9.5, True).w + 12)), 42)

    def paintEvent(self, _):
        p = QPainter(self)
        p.setRenderHints(HINTS)
        p.setOpacity(1 if self.isEnabled() else 0.4)
        b, on, lip = R(self.rect()), self._lit, 1 if self.isDown() else 3
        p.fillPath(rounded(inset(b, 0.5), 5), rgb(0x9A440A if on else 0x0F0E0D))
        cap = R(1, 4 - lip, b.width() - 2, b.height() - 5)
        g = QLinearGradient(cap.topLeft(), cap.bottomLeft())
        g.setColorAt(0, rgb(0xFF8A3A if on else 0x35322E))
        g.setColorAt(1, ACCENT if on else rgb(0x272522))
        p.fillPath(rounded(cap, 4), g)
        p.setPen(QPen(alpha(WHITE, 0.35 if on else 0.12), 1))
        p.drawLine(P(cap.left() + 4, cap.top() + 0.5), P(cap.right() - 4, cap.top() + 0.5))
        ink = DARK if on else CREAM
        stamps.symbol(p, self.symbol, R(cap.center().x() - 8, cap.top() + 5, 16, 16), ink)
        t = block(self.label, 9.5, True)
        t.draw(p, cap.center().x() - t.w / 2, cap.bottom() - t.h - 2, ink)


class Screen(QWidget):
    """Petit afficheur : ce que contient la carte, en vrais chiffres."""
    def __init__(self):
        super().__init__()
        self._cells = []
    @property
    def cells(self): return self._cells
    @cells.setter
    def cells(self, v):
        if v != self._cells:
            self._cells = v
            self.setAccessibleName(", ".join(f"{a} {b}" for a, b in v))
            self.update()
    def paintEvent(self, _):
        p = QPainter(self)
        p.setRenderHints(HINTS)
        q = rounded(inset(R(self.rect()), 1), 4)
        p.fillPath(q, rgb(0x1A0E06))
        p.strokePath(q, QPen(rgb(0x3B3732), 2))
        w = (self.width() - 16) / max(1, len(self._cells))
        for k, (a, b) in enumerate(self._cells):
            write(p, a, 10 + k * w, 6, 8, alpha(ACCENT, 0.6), True, kern=1.5)
            write(p, b, 10 + k * w, 17, 15, ACCENT, True)


class Search(QLineEdit):
    """La recherche : Retour va au suivant, Échap efface."""
    next, leave, quit = pyqtSignal(), pyqtSignal(), pyqtSignal()
    def __init__(self):
        super().__init__()
        self.setPlaceholderText("Chercher")
        self.setClearButtonEnabled(True)
        self.setAccessibleName("Chercher")
    def event(self, e):
        if e.type() == QEvent.Type.KeyPress and e.key() == Qt.Key.Key_Tab: self.leave.emit(); return True
        return super().event(e)
    def keyPressEvent(self, e):
        k = e.key()
        if k in (Qt.Key.Key_Return, Qt.Key.Key_Enter): self.next.emit()
        elif k == Qt.Key.Key_Escape: self.quit.emit()
        elif k == Qt.Key.Key_Down: self.leave.emit()
        else: super().keyPressEvent(e)


class Header(QWidget):
    """Façade du haut : le nom, les touches, l'afficheur, la recherche."""
    HEIGHT = 60
    def __init__(self, groups):
        super().__init__()
        self.groups, self.screen, self.search = groups, Screen(), Search()
        for w in [k for g in groups for k in g] + [self.screen, self.search]: w.setParent(self)

    def resizeEvent(self, _): self.arrange()
    def arrange(self):
        x, y = 140, 8
        for g in self.groups:
            shown = [k for k in g if not k.isHidden()]
            for k in shown: k.move(x, y); x += k.width() + 4
            if shown: x += 7
        right = self.width() - 16
        w = min(180, max(110, right - x - 226))
        self.search.setGeometry(right - w, y + 8, w, 26)
        right -= w + 12
        wide = min(280 if len(self.screen.cells) > 3 else 210, right - x + 8)
        self.screen.setGeometry(right - wide, y, max(0, wide), 42)
        self.screen.setVisible(wide >= 150)

    def paintEvent(self, _):
        p, r = QPainter(self), R(self.rect())
        p.setRenderHints(HINTS)
        pour(p, r, 0x1B1A18, 0x100F0E)
        p.fillRect(R(0, r.bottom() - 1, r.width(), 1), alpha(ACCENT, 0.55))
        x = 18
        for k, c in enumerate("RAMURE"):
            block(c, 16, True).draw(p, x, 19, ACCENT if k == 3 else CREAM)
            x += block("M", 16, True).w + 7


def attributes(s):
    """« nom : valeur », un par ligne."""
    out = []
    for l in lines(s):
        a, c, b = l.strip().partition(":")
        if a.strip() or b.strip(): out.append(Attribute(a.strip(), b.strip()))
    return out


class Sheet(QTextEdit):
    """Une feuille réglée : ce qu'elle lit dans l'idée, ce qu'elle y écrit."""
    ROW = 19
    left = pyqtSignal()
    def __init__(self, parent, title, name, get, put, hint=""):
        super().__init__(parent)
        self.title, self.name, self.get, self.put = title, name, get, put
        self.setAcceptRichText(False)
        self.setFrameShape(QFrame.Shape.NoFrame)
        self.setFont(mono(12))
        self.setTabChangesFocus(True)
        self.document().setDocumentMargin(0)
        self.setViewportMargins(10, 6, 10, 4)
        self.setStyleSheet("QTextEdit{background:#FBF7EE;color:#171512;border-radius:4px;selection-background-color:#FBC49A;selection-color:#171512}")
        self.setToolTip(hint)
        self.setAccessibleName(title.capitalize())
        self.write("")
    def write(self, s):
        self.blockSignals(True)
        self.setPlainText(s)
        f, c = QTextBlockFormat(), QTextCursor(self.document())
        f.setLineHeight(self.ROW, QTextBlockFormat.LineHeightTypes.FixedHeight.value)
        c.select(QTextCursor.SelectionType.Document)
        c.setBlockFormat(f)
        self.document().clearUndoRedoStacks()
        self.blockSignals(False)
    def paintEvent(self, e):
        p = QPainter(self.viewport())
        y = self.ROW - 2 - self.verticalScrollBar().value() % self.ROW
        while y < self.viewport().height(): p.fillRect(0, y, self.viewport().width(), 1, rgb(0xD8CFBE)); y += self.ROW
        p.end()
        super().paintEvent(e)
    def event(self, e):
        # Annuler passe par le menu, qui sait quand les frappes sont épuisées.
        S = QKeySequence.StandardKey
        if e.type() == QEvent.Type.ShortcutOverride and (e.matches(S.Undo) or e.matches(S.Redo)): e.ignore(); return False
        return super().event(e)
    def keyPressEvent(self, e):
        if e.key() == Qt.Key.Key_Escape: self.left.emit()
        else: super().keyPressEvent(e)
    def focusOutEvent(self, e):
        super().focusOutEvent(e)
        if e.reason() not in (Qt.FocusReason.PopupFocusReason, Qt.FocusReason.MenuBarFocusReason): self.parent().commit()


class NotePanel(QWidget):
    """Fiche : note, détail affiché sous le texte, attributs, lien, durée."""
    WIDTH, SMALL = 300, 70
    left = pyqtSignal()
    def __init__(self, editor):
        super().__init__()
        self.editor, self.target, self.typing = editor, None, None
        def text(name): return (lambda i: getattr(i, name)), (lambda i, s: setattr(i, name, s))
        self.pages = [Sheet(self, "NOTE", "Écrire la note", *text("note")), Sheet(self, "DÉTAIL", "Écrire le détail", *text("detail"), "Affiché en petit sous l'idée"),
                      Sheet(self, "ATTRIBUTS", "Écrire les attributs", lambda i: "\n".join(f"{a.name} : {a.value}" if a.value else a.name for a in i.attributes),
                            lambda i, s: setattr(i, "attributes", attributes(s)), "Un par ligne, « nom : valeur »")]
        for s in self.pages:
            s.textChanged.connect(lambda s=s: self.typed(s))
            s.left.connect(self.left)
        self.link, self.time = QLineEdit(self), QLineEdit(self)
        self.link.setPlaceholderText("https://… ou adresse d'une idée")
        self.link.setAccessibleName("Lien")
        self.time.setAccessibleName("Durée")
        self.time.setToolTip("3 = trois minutes, 3:20, 90s, 1h15. Sur un parent, vaut pour toute la branche.")
        for f in (self.link, self.time): f.editingFinished.connect(self.commit_link)

    def top(self, k): return 82 if k == 0 else self.height() - 66 - (len(self.pages) - k) * (self.SMALL + 28) + 22
    def resizeEvent(self, _):
        w, h = self.width() - 32, self.height()
        for k, s in enumerate(self.pages): s.setGeometry(16, self.top(k), w, max(40, self.top(1) - 34 - 82) if k == 0 else self.SMALL)
        self.link.setGeometry(16, h - 38, w - 86, 26)
        self.time.setGeometry(16 + w - 78, h - 38, 78, 26)

    def paintEvent(self, _):
        p, h = QPainter(self), self.height()
        p.setRenderHints(HINTS)
        p.fillRect(self.rect(), PANEL)
        p.fillRect(0, 0, 1, h, rgb(0))
        for k, s in enumerate(self.pages): write(p, s.title, 16, 16 if k == 0 else self.top(k) - 17, 9, ACCENT, True, kern=5)
        write(p, "LIEN", 16, h - 55, 9, ACCENT, True, kern=5)
        write(p, "DURÉE", self.width() - 94, h - 55, 9, ACCENT, True, kern=5)
        b = block(self.editor.current.text or "Idée", 12, True, width=self.width() - 32, gap=1)
        b.draw(p, 16, 36, CREAM, 2 * b.line)

    def refresh(self):
        if self.typing: return
        i = self.editor.current
        other, self.target = self.target != i.id, i.id
        for s in self.pages:
            if other or s.toPlainText() != s.get(i): s.write(s.get(i))
        if other or not self.link.hasFocus(): self.link.setText(i.link)
        if other or not self.time.hasFocus(): self.time.setText(clock(i.seconds) if i.seconds is not None else "")
        self.time.setPlaceholderText(clock(i.sound.seconds) if i.sound else "0:00")
        self.update()

    def typed(self, s):
        t, id = s.toPlainText(), self.target
        i = self.editor.map.find(id)
        if not i or s.get(i) == t: return
        self.typing = s
        self.editor.type(lambda m: s.put(m.find(id), t))

    # Les frappes de la feuille d'abord ; quand il n'y en a plus, la carte.
    @property
    def sheet(self): return next((s for s in self.pages if s.hasFocus()), None)
    def undo(self, back=True):
        """Faux si la feuille n'a rien à annuler."""
        d = self.sheet and self.sheet.document()
        if not d or not (d.isUndoAvailable() if back else d.isRedoAvailable()): return False
        self.sheet.undo() if back else self.sheet.redo()
        return True

    def commit(self):
        if self.typing: s, self.typing = self.typing, None; self.editor.end_typing(s.name)

    def commit_link(self):
        """Aussi appelé avant d'enregistrer ou de fermer, quand le champ a encore le clavier."""
        i = self.editor.map.find(self.target)
        if not i: return
        s, t, id = self.link.text().strip(), self.time.text().strip(), i.id
        if s != i.link: self.editor.set("Changer le lien", id, link=s)
        v = parse(t)
        if t and t != "0" and v is None:
            from PyQt6.QtWidgets import QApplication
            QApplication.beep()
        elif t != (clock(i.seconds) if i.seconds is not None else ""): self.editor.set("Changer la durée", id, seconds=v)
        i = self.editor.map.find(id)
        self.time.setText(clock(i.seconds) if i and i.seconds is not None else "")
