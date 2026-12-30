"""Les sons restent où ils sont sur le disque : la carte retient le chemin, la durée et le dessin de l'onde."""
import array
import json
import mimetypes
import operator
import os
import subprocess
import threading

from PyQt6.QtCore import QObject, QRectF as R, QTimer, QUrl, Qt, pyqtSignal

from .model import Sound
from .prefs import prefs
from .system import QUIET, tool
from .theme import ACCENT, DARK, alpha, disc, inset, poly

MORE = {".opus", ".m4a", ".flac", ".aiff", ".aif", ".caf", ".wma", ".oga", ".ogg", ".aac", ".mka", ".wav", ".mp3"}
COUNT, RATE = 160, 11025


def is_audio(path): return os.path.splitext(path)[1].lower() in MORE or (mimetypes.guess_type(path)[0] or "").startswith("audio/")

def _run(*a, **k):
    try: return subprocess.run(a, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=600, **QUIET, **k).stdout
    except (OSError, subprocess.SubprocessError): return b""

def load(path):
    if not is_audio(path) or not os.path.isfile(path): return None
    path = os.path.abspath(path)
    try:
        d = json.loads(_run(tool("ffprobe"), "-v", "error", "-select_streams", "a:0", "-show_entries", "stream=codec_type:format=duration", "-of", "json", "file:" + path) or b"{}")
        s = float(d["format"]["duration"])
        if not d["streams"] or not 0 < s < 1e7: return None
    except (ValueError, KeyError, TypeError): return None
    return Sound(path, os.path.basename(path), round(s, 1))

def find(s, home):
    """Le chemin noté, sinon à côté de la carte."""
    if os.path.isfile(s.path): return s.path
    p = os.path.join(home, os.path.basename(s.name)) if home else ""
    return p if p and os.path.isfile(p) else None


def measure(path):
    """L'onde : 160 niveaux, de 0 à 255."""
    try: total = float(_run(tool("ffprobe"), "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", "file:" + path))
    except ValueError: return None
    if not 0 < total < 1e7: return None
    def read(*at):
        a = array.array("f")
        raw = _run(tool("ffmpeg"), "-v", "error", *at, "-i", "file:" + path, "-map", "0:a:0", "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-")
        a.frombytes(raw[:len(raw) // 4 * 4])
        return a
    def loud(a): return (sum(map(operator.mul, a, a)) / len(a)) ** 0.5 if len(a) else 0
    if total < 900:
        a = read()
        level = [loud(a[len(a) * k // COUNT:len(a) * (k + 1) // COUNT]) for k in range(COUNT)]
    # Une prise de plusieurs heures : on la goûte à intervalles réguliers.
    else: level = [loud(read("-ss", f"{total * k / COUNT:.2f}", "-t", "0.4")) for k in range(COUNT)]
    top = max(level)
    if not top < float("inf"): return None
    return bytes(0 if top < 0.0005 else min(255, int(255 * (x / top) ** 0.85)) for x in level)


class _Waves(QObject):
    """Calculées une fois en arrière-plan puis rangées dans la carte à l'enregistrement."""
    ready = pyqtSignal()
    _done = pyqtSignal(str, object)
    def __init__(self):
        super().__init__()
        self.cache, self.asked = {}, set()
        self._done.connect(self._take)
    def _take(self, path, w):
        if w: self.cache[path] = w; self.ready.emit()
    def get(self, s, home):
        w = s.wave or self.cache.get(s.path)
        if w or s.path in self.asked: return w
        self.asked.add(s.path)
        u = find(s, home)
        if u: threading.Thread(target=self._work, args=(s.path, u), daemon=True).start()
        return None
    def _work(self, key, path):
        with _one: w = measure(path)
        try: self._done.emit(key, w)
        except RuntimeError: pass
    def filled(self, m):
        """La même carte, ondes comprises, pour l'enregistrer."""
        m = m.copy()
        for i in m.root.all():
            if i.sound and i.sound.wave is None and i.sound.path in self.cache:
                s = i.sound
                i.sound = Sound(s.path, s.name, s.seconds, s.mark, self.cache[s.path])
        return m

_one = threading.Lock()
waves = _Waves()


class _Player(QObject):
    """Un seul son à la fois pour toute l'app, attaché à l'idée qui le porte."""
    changed = pyqtSignal()
    failed = pyqtSignal(str)
    def __init__(self):
        super().__init__()
        self.idea, self.name, self.length, self.playing, self._p, self._seek = None, "", 0.0, False, None, None

    def _make(self):
        from PyQt6.QtMultimedia import QAudioOutput, QMediaPlayer
        self._p, self._out = QMediaPlayer(), QAudioOutput()
        self._p.setAudioOutput(self._out)
        M = QMediaPlayer.MediaStatus
        def status(s):
            if s == M.EndOfMedia: QTimer.singleShot(0, self.stop)
            elif s in (M.LoadedMedia, M.BufferedMedia) and self._seek is not None:
                t, self._seek = self._seek, None
                self._p.setPosition(t)
        def error(e, text):
            if e != QMediaPlayer.Error.NoError and self.idea: self.failed.emit(self.name); QTimer.singleShot(0, self.stop)
        self._p.mediaStatusChanged.connect(status)
        self._p.errorOccurred.connect(error)
        self._tick = QTimer(self, interval=80)
        self._tick.timeout.connect(self.changed)

    @property
    def position(self): return self._p.position() / 1000 if self._p and self.idea else 0
    @property
    def progress(self): return min(1, max(0, self.position / self.length)) if self.length > 0 else 0

    def toggle(self, i, home, at=None):
        """Lance, met en pause ou reprend. Faux si le fichier est introuvable."""
        if not i.sound: return True
        if self.idea == i.id:
            if at is not None: self._p.setPosition(self._ms(at)); self.playing = True
            else: self.playing = not self.playing
            self._p.play() if self.playing else self._p.pause()
            self.changed.emit()
            return True
        u = find(i.sound, home)
        if not u: return False
        self.stop()
        if not self._p: self._make()
        self._out.setVolume(float(prefs.get("volume", 1)))
        self.idea, self.name, self.length, self.playing = i.id, i.sound.name, i.sound.seconds, True
        self._seek = None if at is None else self._ms(at)
        self._p.setSource(QUrl.fromLocalFile(u))
        self._p.play()
        self._tick.start()
        self.changed.emit()
        return True
    def _ms(self, f): return int(self.length * min(0.999, max(0, f)) * 1000)

    def stop(self):
        if not self.idea: return
        self.idea, self.playing = None, False
        self._tick.stop()
        self._p.stop()
        self._p.setSource(QUrl())
        self.changed.emit()

player = _Player()


def button(r): return inset(R(r.x(), r.y(), r.height(), r.height()), r.height() * 0.06)
def track(r): return R(r.x() + r.height() * 1.25, r.y(), max(1, r.width() - r.height() * 1.25), r.height())

def draw(p, r, wave, on, progress, ink):
    """Une onde et son bouton, à l'échelle du cadre : la même dans la carte et dans le conducteur."""
    b, band = button(r), track(r)
    c = b.center()
    disc(p, c, b.width() / 2, ACCENT)
    if on:
        w, h = b.width() * 0.13, b.height() * 0.4
        p.fillRect(R(c.x() - w * 1.6, c.y() - h / 2, w, h), DARK)
        p.fillRect(R(c.x() + w * 0.6, c.y() - h / 2, w, h), DARK)
    else:
        h = b.height() * 0.24
        p.fillPath(poly((c.x() - h * 0.7, c.y() - h), (c.x() + h * 1.1, c.y()), (c.x() - h * 0.7, c.y() + h)), DARK)
    step = max(3, band.height() / 9)
    n, played, rest = max(1, int(band.width() / step)), [], []
    for k in range(n):
        v = max(wave[k * len(wave) // n:max(k * len(wave) // n + 1, (k + 1) * len(wave) // n)], default=0) / 255 if wave else 0
        h = max(step * 0.5, band.height() * v)
        (played if k / n < progress else rest).append(R(band.x() + k * step, band.center().y() - h / 2, step * 0.62, h))
    p.setPen(Qt.PenStyle.NoPen)
    for l, col in ((played, ACCENT), (rest, alpha(ink, 0.55 if wave else 0.25))):
        if l: p.setBrush(col); p.drawRects(l)
    p.setBrush(Qt.BrushStyle.NoBrush)
