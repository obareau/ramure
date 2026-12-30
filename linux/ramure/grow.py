"""La carte qui pousse : chaque idée sort de son parent, l'une après l'autre. Et son GIF animé, fait par ffmpeg."""
import math
import os
import subprocess
import tempfile

from PyQt6.QtCore import QPointF as P, QRectF as R, QTimer
from PyQt6.QtGui import QImage, QPainter
from PyQt6.QtWidgets import QDialog, QDialogButtonBox, QVBoxLayout, QWidget

from . import render
from .model import Failure
from .panels import HINTS
from .system import QUIET, tool
from .theme import ACCENT, CREAM, SHINE, rgb, write


class Sprout:
    """Le mouvement d'une carte qui pousse."""
    START, BIRTH = 0.7, 0.45
    def __init__(self, r, arrows):
        nodes, cover = r.layout.nodes, r.layout.cover
        # Une petite carte prend son temps, une grande ne dure pas plus de dix secondes.
        gap = min(0.28, 8 / max(1, len(nodes)))
        self.r, self.times = r, {n.id: self.START + (k - 1) * gap if k else -1 for k, n in enumerate(nodes)}
        self.arrows = []
        for a in arrows:
            f, t = (self.times.get(cover.get(x, x)) for x in (a.frm, a.to))
            if f is not None and t is not None: self.arrows.append((a, max(f, t) + self.BIRTH))
        self.end = max([0, *self.times.values(), *(t for _, t in self.arrows)]) + self.BIRTH

    def at(self, t):
        """La carte telle qu'elle est à l'instant `t`."""
        r = render.Renderer(self.r.layout, self.r.palette, self.r.images, [a for a, s in self.arrows if s < t])
        r.frames, r.fades = self.pose(t)
        r.arrow_fades = {a.id: min(1, max(0, (t - s) / self.BIRTH)) for a, s in self.arrows}
        r.scale = self.r.scale
        return r

    def pose(self, t):
        """L'état de chaque idée à l'instant `t` : où elle est, et si on la voit."""
        frames, fades = {}, {}
        for n in self.r.layout.nodes:
            f, u = n.frame, frames.get(n.parent)
            if u is None: frames[n.id] = f; continue
            x = min(1, max(0, (t - self.times[n.id]) / self.BIRTH))
            if x <= 0: frames[n.id], fades[n.id] = R(u.center().x(), u.center().y(), 0, 0), 0; continue
            if x >= 1: frames[n.id] = f; continue
            e, a = 1 - (1 - x) ** 3, u.right() if n.side > 0 else u.left() - f.width()
            b = u.center().y() - f.height() / 2
            frames[n.id], fades[n.id] = R(a + (f.x() - a) * e, b + (f.y() - b) * e, f.width(), f.height()), min(1, x * 2)
        return frames, fades


class Grow:
    """Avance image par image, pour que la fenêtre puisse montrer où ça en est."""
    HOLD, FPS = 3.0, 20
    # Assez de points pour lire, pas assez pour peser ; et jamais un côté démesuré.
    PIXELS, SIDE = 1_600_000, 4000

    def __init__(self, m, night, path):
        r = render.Renderer.of(m, night)
        self.sprout, self.area, self.path, self.frame, self.proc = Sprout(r, m.arrows), r.area, path, 0, None
        a = self.area
        k = min(2, math.sqrt(self.PIXELS / (a.width() * a.height())), self.SIDE / max(a.width(), a.height()))
        self.k, self.w, self.h = k, max(1, int(a.width() * k)), max(1, int(a.height() * k))
        self.count = max(1, math.ceil(self.sprout.end * self.FPS)) + 1
        self.tmp = tempfile.TemporaryDirectory(prefix="ramure-")
        # Les couleurs se choisissent sur la carte finie : elle les a toutes.
        full, colors = os.path.join(self.tmp.name, "fin.png"), os.path.join(self.tmp.name, "couleurs.png")
        self._draw(self.sprout.end).save(full)
        self._run(["-i", full, "-vf", "palettegen=stats_mode=full", "-frames:v", "1", colors]).communicate()
        self.log = open(os.path.join(self.tmp.name, "erreurs"), "w+b")
        self.proc = self._run(["-f", "rawvideo", "-pix_fmt", "bgra", "-s", f"{self.w}x{self.h}", "-r", str(self.FPS), "-i", "-", "-i", colors,
                               "-lavfi", "[0][1]paletteuse=dither=none:diff_mode=rectangle", "-final_delay", str(int(self.HOLD * 100)), "-loop", "0", "-f", "gif", path], self.log)

    def _run(self, args, log=subprocess.DEVNULL):
        try: return subprocess.Popen([tool("ffmpeg"), "-v", "error", "-y", *args], stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=log, **QUIET)
        except OSError: raise Failure("il faut le programme ffmpeg pour faire un GIF") from None
    def _draw(self, t):
        i = QImage(self.w, self.h, QImage.Format.Format_RGB32)
        i.fill(self.sprout.r.palette.paper)
        p = QPainter(i)
        p.scale(self.k, self.k)
        p.translate(-self.area.topLeft())
        render.paper(p, self.area, self.sprout.r.palette, 1)
        self.sprout.at(t).draw(p)
        p.end()
        return i

    @property
    def progress(self): return self.frame / self.count
    def step(self):
        """Dessine l'image suivante. Faux quand tout est fait."""
        if self.frame >= self.count: return False
        i = self._draw(self.sprout.end if self.frame == self.count - 1 else self.frame / self.FPS)
        try: self.proc.stdin.write(i.constBits().asstring(i.sizeInBytes()))
        except (BrokenPipeError, ValueError): self.finish()
        self.frame += 1
        return self.frame < self.count
    def finish(self):
        """Attend la fin de l'écriture, et dit ce qui a échoué."""
        try: self.proc.stdin.close()
        except BrokenPipeError: pass
        bad = self.proc.wait()
        self.log.seek(0)
        why = self.log.read().decode(errors="replace").strip()
        self._clean()
        if bad: raise Failure("ffmpeg n'a pas pu écrire le GIF" + (f" : {why.splitlines()[-1]}" if why else ""))
    def cancel(self): self.proc.kill(); self.proc.wait(); self._clean()
    def _clean(self): self.log.close(); self.tmp.cleanup()


def write_gif(m, night, path):
    g = Grow(m, night, path)
    while g.step(): pass
    g.finish()


class Shoot(QWidget):
    """Pendant la fabrication : un câble pousse jusqu'à sa prise."""
    def __init__(self): super().__init__(); self.part = 0.0; self.setFixedSize(340, 60)
    def paintEvent(self, _):
        p, y, z = QPainter(self), 42, self.width() - 16
        p.setRenderHints(HINTS)
        write(p, "La carte pousse…", 4, 2, 12, CREAM, True)
        p.fillRect(R(16, y - 1, z - 16, 2), rgb(0x4A453E))
        p.fillRect(R(z, y - 7, 12, 14), rgb(0x4A453E))
        x = 16 + (z - 16) * self.part
        render.cable(p, P(16, y), P(x, y), 5, ACCENT, SHINE, 1)
        p.fillRect(R(4, y - 7, 12, 14), ACCENT)
        p.fillRect(R(x - 4, y - 5, 10, 10), ACCENT)


class GrowSheet(QDialog):
    """Fabrique le GIF sans figer l'app : une image, puis la main à la fenêtre."""
    def __init__(self, parent, grow):
        super().__init__(parent)
        self.setWindowTitle("GIF animé")
        self.grow, self.shoot, self.error = grow, Shoot(), None
        box, b = QVBoxLayout(self), QDialogButtonBox()
        b.addButton("Annuler", QDialogButtonBox.ButtonRole.RejectRole)
        b.rejected.connect(self.reject)
        box.addWidget(self.shoot)
        box.addWidget(b)
        self.timer = QTimer(self, interval=0)
        self.timer.timeout.connect(self._turn)
        self.timer.start()
    def _turn(self):
        try:
            more = self.grow.step()
            self.shoot.part = self.grow.progress
            self.shoot.update()
            if more: return
            self.timer.stop()
            self.grow.finish()
        except Failure as e: self.timer.stop(); self.error = e
        self.accept()
    def reject(self):
        if self.timer.isActive(): self.timer.stop(); self.grow.cancel()
        super().reject()
