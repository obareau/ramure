"""Le conducteur : la carte se déroule idée par idée, en grand, avec le temps qui passe."""
from datetime import datetime, timedelta

from PyQt6.QtCore import QRectF as R, QTimer, Qt, pyqtSignal
from PyQt6.QtGui import QPainter, QTextBlockFormat, QTextCursor
from PyQt6.QtWidgets import QApplication, QFrame, QScrollArea, QTextEdit, QWidget

from . import pictures, render, sound
from .awake import Awake
from .editor import nothing
from .model import flat
from .panels import HINTS, KeyCap, Screen
from .rundown import Rundown, Stopwatch, clock
from .theme import ACCENT, CREAM, DARK, NIGHT, PANEL, alpha, block, css, mono, rgb, rounded, write


def title(i): return i.text or ("Image" if i.picture else "Idée")
def name(i): return flat(title(i))


class Running(QWidget):
    """L'ordre de passage."""
    ROW = 30
    pick = pyqtSignal(int)
    def __init__(self): super().__init__(); self.steps, self.at = [], 0; self.setAccessibleName("Ordre de passage")
    def rect_of(self, k): return R(8, 8 + k * self.ROW, self.width() - 16, self.ROW - 3)
    def paintEvent(self, e):
        p = QPainter(self)
        p.setRenderHints(HINTS)
        p.fillRect(e.rect(), PANEL)
        timed = any(s.budget > 0 for s in self.steps)
        first = max(0, int((e.rect().top() - 8) // self.ROW))
        for k in range(first, min(len(self.steps), first + e.rect().height() // self.ROW + 3)):
            s, r, on = self.steps[k], self.rect_of(k), k == self.at
            a = 1 if on else 0.38 if k < self.at else 0.92
            ink, dim, x = alpha(DARK if on else CREAM, a), alpha(DARK if on else CREAM, 0.8 if on else a * 0.65), r.x() + 6
            if on: p.fillPath(rounded(r, 4), ACCENT)
            if timed: write(p, clock(s.start), x, r.y() + 7, 9.5, dim); x += 48
            x += min(s.depth, 5) * 9
            t = clock(s.budget) if s.budget > 0 else ""
            w = block(t, 9.5).w
            write(p, t, r.right() - w - 6, r.y() + 7, 9.5, dim)
            write(p, ("▨ " if s.veiled else "") + ("♪ " if s.idea.sound else "") + name(s.idea), x, r.y() + 6, 11, ink, s.depth < 2, max(0, r.right() - w - 14 - x))
    def mouseReleaseEvent(self, e):
        k = int((e.position().y() - 8) // self.ROW)
        if 0 <= k < len(self.steps): self.pick.emit(k)


class Plates: path = title = detail = wave = picture = note = foot = R(); size = 0


class Stage(QWidget):
    """La scène : l'idée en cours."""
    def __init__(self, owner):
        super().__init__()
        self.owner = owner
    @property
    def zoom(self): return min(2.2, max(0.75, min(self.width() / 900, self.height() / 700)))
    @staticmethod
    def small(i): return "\n".join(x for x in [i.detail] + [f"{a.name} : {a.value}" for a in i.attributes] if x)

    @property
    def plates(self):
        q, z, i = Plates(), self.zoom, self.owner.step.idea
        left, gap = 60 * z, 18 * z
        q.foot = R(left, self.height() - 92 * z, max(50, self.width() - left - 36 * z), 76 * z)
        w, y, floor = q.foot.width(), 34 * z, q.foot.y() - gap
        pic = i.picture
        if pic and pic.width > 0:
            # Sans texte, l'image prend toute la scène ; sinon la moitié droite.
            alone, t = not i.text and not i.note, y + 26 * z
            r = R(left, t, w, floor - t) if alone else R(left + w * 0.58, t, w * 0.42, floor - t)
            k = max(0, min(r.width() / pic.width, r.height() / pic.height))
            a, b = pic.width * k, pic.height * k
            q.picture = R(r.center().x() - a / 2 if alone else r.right() - a, r.center().y() - b / 2 if alone else r.y(), a, b)
            if not alone: w = w * 0.58 - gap
        q.path = R(left, y, q.foot.width(), 20 * z)
        y += 26 * z
        if i.text or not pic:
            # Le plus grand corps qui tienne, sans couper un mot.
            limit, t = (floor - y) * (0.36 if i.note else 0.62), title(i)
            q.size = min(54 * z, max(16, w / (max(map(len, t.split()), default=1) * 0.61)))
            while q.size > 16 and block(t, q.size, True, width=w).h > limit: q.size -= 2
            q.title = R(left, y, w, min(block(t, q.size, True, width=w).h, max(0, floor - y)))
            y = q.title.bottom() + gap * 0.7
        s = self.small(i)
        if s:
            q.detail = R(left, y, w, min(block(s, 16 * z, width=w).h, max(0, floor - y)))
            y = q.detail.bottom() + gap
        if i.sound:
            q.wave = R(left, y, w, 56 * z)
            y = q.wave.bottom() + 26 * z
        q.note = R(left, y, w, max(0, floor - y))
        return q

    def paintEvent(self, _):
        o, p, q, z = self.owner, QPainter(self), self.plates, self.zoom
        p.setRenderHints(HINTS)
        s, i, home, pl = o.step, o.step.idea, o.home(), sound.player
        render.paper(p, R(self.rect()), NIGHT, 1)
        # La trame de la section, comme sur son boîtier.
        render.weave(p, s.path[1] if len(s.path) > 1 else i.text, R(0, 0, 24 * z, self.height()), css(i.look.edge) or ACCENT, max(2, round(4 * z)))
        t = ("▨ VOILÉ  " if s.veiled else "") + " › ".join(s.path)
        most = int(q.path.width() / block("0", 12 * z, True).w)
        write(p, t if len(t) <= most else "…" + t[1 - most:], q.path.x(), q.path.y(), 12 * z, ACCENT, True)
        img = pictures.image(i.picture.id, o.editor.map.images) if i.picture else None
        if img is not None: p.drawImage(q.picture, img)
        if q.size: block(title(i), q.size, True, width=q.title.width()).draw(p, q.title.x(), q.title.y(), CREAM, q.title.height() + 4)
        d = self.small(i)
        if d: block(d, 16 * z, width=q.detail.width()).draw(p, q.detail.x(), q.detail.y(), alpha(CREAM, 0.7), q.detail.height() + 4)
        dim = alpha(CREAM, 0.6)
        if i.sound:
            on = pl.idea == i.id
            sound.draw(p, q.wave, sound.waves.get(i.sound, home), on and pl.playing, pl.progress if on else 0, CREAM)
            t = i.sound.name + (" — fichier introuvable" if not sound.find(i.sound, home) else f"   {clock(pl.position)} / {clock(i.sound.seconds)}" if on else f"   {clock(i.sound.seconds)}")
            write(p, t, sound.track(q.wave).x(), q.wave.bottom() + 4 * z, 11 * z, dim)
        # Pied : le temps de cette idée, puis la suite.
        f, allot, spent = q.foot, s.end - s.start, o.spent
        over = 0 < allot < spent
        hue = rgb(0xE5533D) if over else ACCENT
        p.fillRect(R(f.x(), f.y(), f.width(), 8 * z), rgb(0x2A2622))
        if allot > 0: p.fillRect(R(f.x(), f.y(), f.width() * min(1, spent / allot), 8 * z), hue)
        y = f.y() + 18 * z
        write(p, "CETTE IDÉE  " + clock(spent) + (" / " + clock(allot) if allot > 0 else ""), f.x(), y, 14 * z, hue, True)
        # Un son lancé plus tôt continue : on le rappelle.
        if pl.idea and pl.idea != i.id:
            t = f"♪ {pl.name}  −{clock(max(0, pl.length - pl.position))}"
            write(p, t, max(f.center().x(), f.right() - block(t, 11 * z).w), y + 2 * z, 11 * z, dim)
        n = o.next
        write(p, "ENSUITE  " + name(n.idea) + (f"  ({clock(n.budget)})" if n.budget > 0 else "") if n else "FIN DE LA CARTE", f.x(), y + 24 * z, 14 * z, alpha(CREAM, 0.75), False, f.width())

    def mousePressEvent(self, e):
        self.owner.setFocus()
        w, x = self.plates.wave, e.position().x()
        if self.owner.step.idea.sound and w.contains(e.position()):
            t = sound.track(w)
            self.owner.listen(None if x < t.x() else (x - t.x()) / t.width())


class Conductor(QWidget):
    def __init__(self, editor):
        super().__init__()
        self.editor, self.top, self.at, self.watch, self.entered = editor, None, 0, Stopwatch(), 0.0
        self.home = self.leave = self.game = self.lost = nothing
        self.awake = Awake("Conducteur à l'antenne")
        self.plan = Rundown(editor.map.root, editor.map.two_sided)
        self.setFocusPolicy(Qt.FocusPolicy.StrongFocus)
        K = KeyCap
        self.go_key = K("clock", "CHRONO", "Lancer ou arrêter le chronomètre (Espace)", self.start_stop)
        self.back_key = K("arrow180", "AVANT", "Idée précédente (←)", lambda: self.go(self.at - 1))
        self.next_key = K("arrow0", "SUITE", "Idée suivante (→)", lambda: self.go(self.at + 1))
        self.play_key = K("music", "ÉCOUTER", "Lancer ou arrêter le son (Retour)", self.listen)
        self.keys = [self.go_key, self.back_key, self.next_key, self.play_key,
                     K("disc:0", "À ZÉRO", "Remettre le chronomètre à zéro et revenir au début (R)", self.zero),
                     K("die", "DÉ", "Tirer au sort parmi les enfants, ou lancer le dé écrit (D)", lambda: self.game("d")),
                     K("big", "PLEIN ÉCRAN", "Plein écran (F)", self.full), K("disc:×", "CARTE", "Revenir à la carte ; le chronomètre et le son continuent (Échap)", lambda: self.leave())]
        self.screen, self.list, self.stage, self.scroll = Screen(), Running(), Stage(self), QScrollArea()
        self.scroll.setFrameShape(QFrame.Shape.NoFrame)
        self.scroll.setHorizontalScrollBarPolicy(Qt.ScrollBarPolicy.ScrollBarAlwaysOff)
        self.scroll.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self.scroll.setWidget(self.list)
        self.list.pick.connect(self.go)
        for w in self.keys + [self.screen, self.stage, self.scroll]: w.setParent(self)
        self.note = QTextEdit(self.stage)
        self.note.setReadOnly(True)
        self.note.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self.note.setFrameShape(QFrame.Shape.NoFrame)
        self.note.setStyleSheet("QTextEdit{background:transparent;color:#F3EEE3}")
        self.note.viewport().setAutoFillBackground(False)
        self.note.setTextInteractionFlags(Qt.TextInteractionFlag.NoTextInteraction)
        self.note.document().setDocumentMargin(0)
        self.timer = QTimer(self, interval=200)
        self.timer.timeout.connect(self.tick)
        sound.player.changed.connect(self.tick)
        sound.waves.ready.connect(self.tick)
        self.show_step()

    def finish(self): self.timer.stop(); self.awake.stop()
    @property
    def step(self): return self.plan.steps[min(self.at, len(self.plan.steps) - 1)]
    @property
    def next(self): return self.plan.steps[self.at + 1] if self.at + 1 < len(self.plan.steps) else None
    @property
    def busy(self): return self.watch.running
    @property
    def spent(self): return max(0, self.watch.read() - self.entered)
    def _where(self, id): return next((k for k, s in enumerate(self.plan.steps) if s.idea.id == id), None)

    # conduite

    def open(self, branch, id):
        """Ouvre sur l'idée choisie, sauf si l'émission a déjà commencé : on la reprend où elle en était."""
        fresh = not self.busy and self.watch.read() == 0
        if fresh: self.top = branch
        self.reload()
        if fresh and self._where(id) is not None: self.at = self._where(id)
        self.show_step()
    def reload(self):
        """La carte a changé : on garde l'idée en cours."""
        id, m = self.step.idea.id, self.editor.map
        root = m.find(self.top) if self.top else None
        self.plan = Rundown(root or m.root, root is None and m.two_sided)
        k = self._where(id)
        self.at = min(self.at, len(self.plan.steps) - 1) if k is None else k
        self.show_step()
    def go(self, k):
        if 0 <= k < len(self.plan.steps) and k != self.at: self.at, self.entered = k, self.watch.read(); self.show_step()
    def go_to(self, id):
        k = self._where(id)
        if k is not None: self.go(k)
    def start_stop(self):
        self.watch.toggle()
        if self.busy: self.timer.start(); self.awake.start()
        else: self.finish()
        self.tick()
    def zero(self):
        if self.busy: self.start_stop()
        self.watch, self.entered, self.at = Stopwatch(), 0.0, 0
        self.show_step()
    def listen(self, at=None):
        """Le son de l'idée ; s'il n'y en a pas, arrête celui qui joue encore."""
        i = self.step.idea
        if not i.sound: sound.player.stop() if sound.player.idea else QApplication.beep()
        elif not sound.player.toggle(i, self.home(), at): self.lost(i.id)
        self.tick()
    def full(self):
        w = self.window()
        w.showNormal() if w.isFullScreen() else w.showFullScreen()

    def keyPressEvent(self, e):
        K, k, M = Qt.Key, e.key(), Qt.KeyboardModifier
        if e.modifiers() & (M.ControlModifier | M.AltModifier | M.MetaModifier): super().keyPressEvent(e); return
        if k in (K.Key_Right, K.Key_Down, K.Key_PageDown): self.go(self.at + 1)
        elif k in (K.Key_Left, K.Key_Up, K.Key_PageUp): self.go(self.at - 1)
        elif k == K.Key_Home: self.go(0)
        elif k == K.Key_End: self.go(len(self.plan.steps) - 1)
        elif e.isAutoRepeat(): pass
        elif k == K.Key_Space: self.start_stop()
        elif k in (K.Key_Return, K.Key_Enter): self.listen()
        elif k == K.Key_Escape: self.leave()
        elif k == K.Key_R: self.zero()
        elif k == K.Key_F: self.full()
        elif e.text().lower() in ("d", "p", "v", "m", "n"): self.game(e.text().lower())

    # affichage

    def tick(self):
        if self.isHidden() and not self.busy: return
        e, t = self.watch.read(), self.plan.total
        late = self.plan.late(self.at, e)
        self.screen.cells = [("ÉCOULÉ", clock(e)), ("RESTE", clock(t - e) if t > 0 else "–"),
                             ("RYTHME", "OK" if t > 0 else "–") if abs(late) < 5 else ("RETARD" if late > 0 else "AVANCE", clock(abs(late))),
                             ("FIN PRÉVUE", f"{datetime.now() + timedelta(seconds=self.plan.left(self.at, e)):%H:%M}" if t > 0 else "–")]
        self.go_key.lit, self.play_key.lit = self.busy, sound.player.playing
        self.play_key.setEnabled(bool(self.step.idea.sound or sound.player.idea))
        self.stage.update()

    def show_step(self):
        self.back_key.setEnabled(self.at > 0)
        self.next_key.setEnabled(bool(self.next))
        i = self.step.idea
        self.list.steps, self.list.at = self.plan.steps, self.at
        self.list.update()
        if self.note.toPlainText() != i.note: self.note.setPlainText(i.note)
        self.stage.setAccessibleName(i.text)
        self.stage.setAccessibleDescription("\n".join(x for x in (i.detail, i.note) if x))
        self.arrange()
        self.tick()
        r = self.list.rect_of(self.at).toRect()
        self.scroll.ensureVisible(r.center().x(), r.center().y(), 0, Running.ROW * 4)

    def resizeEvent(self, _): self.arrange()
    def arrange(self):
        w, h, x = self.width(), self.height(), 16
        for n, k in enumerate(self.keys):
            if n in (1, 3, 5, 6): x += 10
            k.move(x, 8)
            x += k.width() + 4
        self.screen.setGeometry(max(x + 10, w - 416), 8, max(0, min(400, w - 26 - x)), 42)
        side = int(min(320, w * 0.28))
        self.scroll.setGeometry(0, 60, side, max(0, h - 60))
        self.list.resize(side, max(h - 60, len(self.plan.steps) * Running.ROW + 16))
        self.stage.setGeometry(side, 60, w - side, max(0, h - 60))
        n = self.stage.plates.note
        self.note.setGeometry(n.toRect())
        self.note.setVisible(bool(self.step.idea.note) and n.height() >= 24)
        self.note.setFont(mono(round(18 * self.stage.zoom)))
        f, c = QTextBlockFormat(), QTextCursor(self.note.document())
        f.setLineHeight(6 * self.stage.zoom, QTextBlockFormat.LineHeightTypes.LineDistanceHeight.value)
        c.select(QTextCursor.SelectionType.Document)
        c.setBlockFormat(f)
    def paintEvent(self, _):
        p = QPainter(self)
        p.fillRect(self.rect(), PANEL)
        p.fillRect(R(0, 59, self.width(), 1), alpha(ACCENT, 0.6))
