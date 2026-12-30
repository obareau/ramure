"""Les modèles : des cartes d'où partir. Ceux de Ramure, et ceux qu'on range soi-même dans un dossier."""
import os
import time
from dataclasses import dataclass, replace
from functools import cache
from pathlib import Path

from PyQt6.QtCore import QEvent, QFile, QRectF as R, QSaveFile, QStandardPaths, QTimer, Qt
from PyQt6.QtGui import QAction, QImage, QPainter, QPen
from PyQt6.QtWidgets import QAbstractButton, QFrame, QMenu, QScrollArea, QStyle, QWidget

from . import render
from .dialogs import tell
from .grow import Sprout
from .model import Attribute, Failure, Idea, Look, MindMap, lines, natural
from .panels import HINTS
from .prefs import prefs
from .system import file_name
from .theme import ACCENT, CREAM, DAY, NIGHT, PANEL, alpha, inset, rgb, rounded, write


@dataclass
class Model:
    name: str
    line: str
    map: MindMap
    # Le fichier d'un modèle à soi ; absent pour ceux de Ramure.
    file: Path = None
    def start(self):
        """Une carte neuve d'après ce modèle : rien ne la relie à lui, et rien n'y est encore fait."""
        return self.map.renewed()


def folder(): return Path(os.environ.get("RAMURE_MODELES") or os.path.join(QStandardPaths.writableLocation(QStandardPaths.StandardLocation.GenericDataLocation), "Ramure", "Modèles"))

def own():
    """Par ordre alphabétique. Un fichier illisible est passé sous silence, pas effacé."""
    out = []
    try: files = [f for f in folder().iterdir() if f.suffix.lower() == ".ramure" and not f.name.startswith(".")]
    except OSError: return out
    for f in files:
        try: m = MindMap.load(f.read_bytes())
        except (OSError, Failure): continue
        n = m.root.count
        out.append(Model(f.stem, f"{n} idée{'s' if n > 1 else ''}", m, f))
    return sorted(out, key=lambda m: natural(m.name))

def clean(s):
    """Un nom de fichier sans piège, ou rien s'il n'en reste rien."""
    return file_name(" ".join(lines(s)).replace("/", "-").replace(":", "-").replace("\0", "").strip().lstrip(".")[:60].strip()) or None
def path(name): return folder() / (name + ".ramure")

def write_file(file, data):
    """Le fichier n'est remplacé qu'une fois le nouveau entièrement écrit."""
    f = QSaveFile(str(file))
    if not f.open(QSaveFile.OpenModeFlag.WriteOnly) or f.write(data) != len(data) or not f.commit(): raise Failure(f"« {Path(file).name} » n'a pas pu être enregistré : {f.errorString()}")

def save(m, name):
    folder().mkdir(parents=True, exist_ok=True)
    write_file(path(name), m.dump())


def _i(t, *kids, edge=None, **k):
    i = Idea(t, list(kids), **k)
    if edge: i.look = Look(edge=edge)
    return i
def _g(n, v): return Attribute(n, v)
def _card(t, right, left=()):
    """Répartit les branches des deux côtés : les premières à droite."""
    for l, s in ((right, 1), (left, -1)):
        for i in l: i.side = s
    return MindMap(Idea(t, [*right, *left]), two_sided=bool(left))
def _brace(m, branch, text):
    b = next(k for k in m.root.children if k.text == branch)
    b.children.append(Idea(text, gathers=[k.id for k in b.children]))

@cache
def built_in():
    red, green, orange = "#D64533", "#5E8C4A", "#F97316"
    project = _card("Nom du projet", [_i("Pourquoi", _i("Le problème"), _i("Ce que ça change")), _i("Étapes", _i("Première version", icons=["full-1"]), _i("Essais", icons=["full-2"]), _i("Sortie", icons=["full-3"]))],
                    [_i("Moyens", _i("Avec qui"), _i("Budget", attributes=[_g("Dépensé", "0/10")])), _i("Risques", _i("Ce qui peut bloquer"), edge=red)])
    _brace(project, "Étapes", "fini quand…")
    meeting = _card("Réunion du…", [_i("Ordre du jour", _i("Premier point"), _i("Deuxième point")), _i("Décisions", _i("On a décidé que…", lamp=True), edge=green)],
                    [_i("Présents", _i("Qui"), _i("Excusés")), _i("À faire", _i("Quoi, par qui"), _i("Pour quand"), edge=orange)])
    choice = _card("Faut-il… ?", [_i("Pour", _i("Ce qu'on y gagne"), _i("Ce que ça permet"), edge=green)], [_i("Contre", _i("Ce que ça coûte"), _i("Ce qu'on perd"), edge=red)])
    _brace(choice, "Pour", "si on le fait")
    _brace(choice, "Contre", "si on ne le fait pas")
    story = _card("Titre de l'histoire", [_i("Début", _i("La situation"), _i("Ce qui la bouscule")), _i("Milieu", _i("L'obstacle"), _i("Le retournement")), _i("Fin", _i("Ce qui a changé"))],
                  [_i("Personnages", _i("Qui veut quoi"), _i("Qui l'en empêche")), _i("Lieux", _i("Où, quand"))])
    story.set_level(2, replace(story.level(2), italic=True))
    show = _card("Titre de l'émission", [_i("Ouverture", seconds=60.0), _i("Premier sujet", _i("Lancement", seconds=30.0), _i("Entretien", seconds=480.0)), _i("Pause musicale", seconds=210.0),
                                         _i("Second sujet", _i("Lancement", seconds=30.0), _i("Chronique", seconds=300.0)), _i("Fin", seconds=45.0)])
    game = _card("Nom du scénario", [_i("Scène d'ouverture", _i("Ce que voient les joueurs")),
                                     _i("Affrontement", _i("Adversaire A", attributes=[_g("Init", "+2"), _g("*PV", "6/6")]), _i("Adversaire B", attributes=[_g("Init", "+1"), _g("*PV", "4/4")]))],
                 [_i("Rencontre d6", _i("1-3 : rien"), _i("4-5 : une trace"), _i("6 : quelqu'un")), _i("La vérité", _i("Ce qu'ils ignorent"), secret=True)])
    return [Model("Projet", "but, étapes, moyens, risques", project), Model("Réunion", "ordre du jour, décisions, suites", meeting), Model("Décision", "le pour, le contre, la conclusion", choice),
            Model("Histoire", "trois temps, personnages, lieux", story), Model("Émission", "un conducteur déjà minuté", show), Model("Partie de jeu", "scènes, table de rencontre, secret", game)]


class Slot(QAbstractButton):
    """Une carte posée sur l'étagère, qui pousse quand on passe dessus. Cliquer l'ouvre."""
    W, H, FOOT = 411, 194, 46
    def __init__(self, shelf, m, night):
        super().__init__(shelf.rack)
        self.shelf, self.model, self.night, self._on, self.picture, self.time = shelf, m, night, False, None, 0.0
        self.still = render.Renderer.of(m.map, night)
        self.sprout, self.area = Sprout(self.still, m.map.arrows), self.still.area
        self.setFixedSize(self.W, self.H)
        self.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self.setAccessibleName(m.name)
        self.setAccessibleDescription("Ouvrir une nouvelle carte d'après ce modèle : " + m.line)
        if m.file: self.setToolTip("Clic droit pour le retirer")
        self.timer = QTimer(self, interval=33)
        self.timer.timeout.connect(self._turn)
        self.clicked.connect(lambda: shelf.take(m))
    @property
    def on(self): return self._on
    @on.setter
    def on(self, v):
        if v == self._on: return
        self._on = v
        # Une très grande carte reste immobile : la redessiner à chaque image ramerait.
        if v and self.model.map.root.count <= 150 and self.style().styleHint(QStyle.StyleHint.SH_Widget_Animation_Duration): self.time, self.last = 0.0, time.monotonic(); self.timer.start()
        else: self.timer.stop()
        self.update()
    def _turn(self):
        now = time.monotonic()
        self.time, self.last = self.time + (now - self.last) * 1.7, now
        if self.time >= self.sprout.end: self.timer.stop()
        self.update()
    def enterEvent(self, _): self.shelf.choose(self)
    def contextMenuEvent(self, e):
        if not self.model.file: return
        m, a = QMenu(self), QAction(f"Mettre « {self.model.name} » à la corbeille", self)
        a.triggered.connect(lambda: self.shelf.remove(self.model))
        m.addAction(a)
        m.popup(e.globalPos())

    def _paint(self, p, r, box):
        r.scale = max(0.36, min(box.width() / self.area.width(), box.height() / self.area.height()))
        p.save()
        k = min(box.width() / self.area.width(), box.height() / self.area.height())
        p.translate(box.center() - self.area.center() * k)
        p.scale(k, k)
        r.draw(p)
        p.restore()

    def paintEvent(self, _):
        p, pal = QPainter(self), NIGHT if self.night else DAY
        p.setRenderHints(HINTS)
        b = inset(R(self.rect()), 3).translated(0, 1 if self.isDown() else 0)
        body, sheet = rounded(b, 8), R(b.x(), b.y(), b.width(), b.height() - self.FOOT)
        p.fillPath(body, rgb(0x23211E))
        p.save()
        p.setClipPath(body)
        render.weave(p, self.model.name, R(b.x(), sheet.bottom(), 12, self.FOOT), ACCENT)
        p.setClipRect(sheet, Qt.ClipOperation.IntersectClip)
        render.paper(p, sheet, pal, 0.6)
        box = inset(sheet, -10, -6)  # la marge de l'export est de trop ici
        if self.timer.isActive(): self._paint(p, self.sprout.at(self.time), box)
        else:
            k = 2 * self.devicePixelRatioF()
            if not self.picture:
                self.picture = QImage(int(box.width() * k), int(box.height() * k), QImage.Format.Format_ARGB32_Premultiplied)
                self.picture.fill(0)
                q = QPainter(self.picture)
                q.setRenderHints(HINTS)
                q.scale(k, k)
                self._paint(q, self.still, R(0, 0, box.width(), box.height()))
                q.end()
            p.drawImage(box, self.picture)
        p.restore()
        write(p, self.model.name, b.x() + 22, sheet.bottom() + 7, 12.5, ACCENT if self._on else CREAM, True, b.width() - 32)
        write(p, self.model.line, b.x() + 22, sheet.bottom() + 25, 9.5, alpha(CREAM, 0.6), False, b.width() - 32)
        p.strokePath(body, QPen(ACCENT if self._on else rgb(0x4A453E), 2.5 if self._on else 1))


class Rack(QWidget):
    def __init__(self): super().__init__(); self.heads, self.hint = [], None
    def paintEvent(self, e):
        p = QPainter(self)
        p.setRenderHints(HINTS)
        p.fillRect(e.rect(), PANEL)
        for t, y in self.heads: write(p, t, 21, y, 9.5, ACCENT, True, kern=3)
        if self.hint: write(p, "Ouvre une carte qui te sert souvent, puis Fichier → Enregistrer comme modèle…", 21, self.hint, 11, alpha(CREAM, 0.6))


class Shelf(QScrollArea):
    """L'étagère. Flèches, Retour, Échap."""
    GAP, COLUMNS = 18, 2
    def __init__(self, open):
        super().__init__()
        self.open, self.slots, self.at, self.rack = open, [], 0, Rack()
        self.setWindowTitle("Nouvelle carte d'après un modèle")
        self.setFrameShape(QFrame.Shape.NoFrame)
        self.setHorizontalScrollBarPolicy(Qt.ScrollBarPolicy.ScrollBarAlwaysOff)
        self.setStyleSheet("QScrollArea{background:#1B1A18}")
        self.setWidget(self.rack)
        w = self.GAP + self.COLUMNS * (Slot.W + self.GAP) + 14
        self.setFixedWidth(w)
        self.setMinimumHeight(320)
        self.resize(w, 730)

    def fill(self):
        for s in self.slots: s.hide(); s.deleteLater()
        self.slots, self.rack.heads, self.rack.hint = [], [], None
        w, h, y, night = Slot.W + self.GAP, Slot.H + self.GAP, 18, prefs.on("nuit")
        for t, l in (("CEUX DE RAMURE", built_in()), ("LES TIENS", own())):
            self.rack.heads.append((t, y))
            y += 26
            for k, m in enumerate(l):
                s = Slot(self, m, night)
                s.move(self.GAP + k % self.COLUMNS * w, y + k // self.COLUMNS * h)
                s.show()
                self.slots.append(s)
            if not l: self.rack.hint = y; y += 44
            y += (len(l) + self.COLUMNS - 1) // self.COLUMNS * h + 6
        self.rack.resize(self.GAP + self.COLUMNS * w, y)
        self.at = min(self.at, len(self.slots) - 1)
        self.rack.update()
    def show_up(self):
        if not self.isVisible(): self.fill()
        self.show()
        self.raise_()
        self.activateWindow()
        self.setFocus()
    def take(self, m): self.close(); self.open(m.start())
    def remove(self, m):
        # Jamais effacé pour de bon : si la corbeille refuse, le modèle reste.
        f = QFile(str(m.file))
        if not f.moveToTrash(): tell(self, "Le modèle est resté en place", f.errorString())
        self.fill()
    def changeEvent(self, e):
        # Un modèle a pu être ajouté depuis le gestionnaire de fichiers.
        if e.type() == QEvent.Type.ActivationChange and self.isActiveWindow() and [m.file for m in own()] != [s.model.file for s in self.slots if s.model.file]: self.fill()
        super().changeEvent(e)
    def closeEvent(self, e):
        for s in self.slots: s.on = False
        super().closeEvent(e)

    def choose(self, s):
        self.at = self.slots.index(s)
        for x in self.slots: x.on = x is s
        self.ensureWidgetVisible(s, 0, 10)
    def move_to(self, dx, dy):
        """La carte la plus proche dans cette direction."""
        a = self.slots[self.at]
        if not a.on: self.choose(a); return
        def gap(s): return abs(s.x() - a.x()) + abs(s.y() - a.y()) * 4
        l = [s for s in self.slots if s is not a and (s.y() == a.y() and (s.x() - a.x()) * dx > 0 if dx else (s.y() - a.y()) * dy > 0)]
        if l: self.choose(min(l, key=gap))
    def keyPressEvent(self, e):
        K, k = Qt.Key, e.key()
        way = {K.Key_Left: (-1, 0), K.Key_Right: (1, 0), K.Key_Up: (0, -1), K.Key_Down: (0, 1)}.get(k)
        if way: self.move_to(*way)
        elif k in (K.Key_Return, K.Key_Enter): self.take(self.slots[self.at].model)
        elif k == K.Key_Escape: self.close()
        else: super().keyPressEvent(e)
