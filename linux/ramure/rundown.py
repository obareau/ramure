"""La carte mise à plat pour l'antenne, et les durées."""
import re
import time
from dataclasses import dataclass, field

from .model import flat


def clock(s):
    n, sign = int(abs(s) + 0.5), "−" if s <= -0.5 else ""
    return sign + (f"{n // 3600}:{n // 60 % 60:02}:{n % 60:02}" if n >= 3600 else f"{n // 60}:{n % 60:02}")

def parse(raw):
    """« 3 » vaut trois minutes ; aussi « 3:20 », « 90s », « 2m30 », « 1h15 »."""
    s = raw.lower().replace(" ", "").replace("\u00a0", "").replace(",", ".")
    def ok(v): return float(int(v + 0.5)) if 0 < v <= 86400 else None
    if ":" in s:
        p = s.split(":")
        if len(p) not in (2, 3) or not all(re.fullmatch(r"[0-9]+", x) for x in p) or any(int(x) >= 60 for x in p[1:]) or int(p[0]) >= 10000: return None
        t = 0
        for x in p: t = t * 60 + int(x)
        return ok(t)
    if re.fullmatch(r"[0-9]+(\.[0-9]*)?|\.[0-9]+", s): return ok(float(s) * 60)
    total, unit, at = 0, 4, 0
    while at < len(s):
        m = re.compile(r"([0-9]{1,5})([^0-9]*)").match(s, at)
        if not m: return None
        at, u = m.end(), m[2]
        # Sans unité à la fin, c'est l'unité juste en dessous : 1h15, 2m30.
        k = {"h": 3, "m": 2, "min": 2, "mn": 2, "'": 2, "s": 1, "sec": 1, '"': 1, "": unit - 1}.get(u, 0)
        if not 0 < k < unit: return None
        unit = k
        total += int(m[1]) * (0, 1, 60, 3600)[k]
    return ok(total)


@dataclass
class Step:
    idea: object
    depth: int
    path: list = field(default_factory=list)
    veiled: bool = False
    start: float = 0.0
    end: float = 0.0
    budget: float = 0.0


class Rundown:
    """L'ordre de passage et l'heure prévue de chaque idée. Au centre, le côté droit d'abord."""
    def __init__(self, root, two_sided):
        self.steps = []
        self.total = self._go(root, 0, [], 0.0, None, two_sided, False)

    def _go(self, i, depth, path, start, limit, two, veiled):
        """Une durée posée sur un parent vaut pour toute sa branche ; ses enfants sans durée se la partagent."""
        me, sound = Step(i, depth, path, veiled, start), i.sound.seconds if i.sound else 0
        self.steps.append(me)
        kids = [k for k in i.children if k.side != -1] + [k for k in i.children if k.side == -1] if depth == 0 and two else i.children
        inner = limit if i.seconds is None else start + i.seconds
        t = start + sound
        for k in kids: t += self._go(k, depth + 1, path + [flat(i.text)], t, inner, two, veiled or k.secret)
        me.budget = max(i.seconds or 0, t - start)
        me.end = start + me.budget if i.seconds is not None else start + sound if sound > 0 else max(start, limit if limit is not None else start)
        return me.budget

    def late(self, k, elapsed):
        """Retard (positif) ou avance (négatif) quand on en est à `k`."""
        if self.total <= 0 or not 0 <= k < len(self.steps): return 0
        s = self.steps[k]
        return elapsed - s.end if elapsed > s.end else min(0, elapsed - s.start)
    def left(self, k, elapsed):
        if not 0 <= k < len(self.steps): return 0
        s = self.steps[k]
        return max(0, self.total - min(s.end, max(s.start, elapsed)))


class Stopwatch:
    """Chronomètre qui survit aux pauses."""
    def __init__(self): self.kept, self.since = 0.0, None
    @property
    def running(self): return self.since is not None
    def read(self, now=None): return self.kept + (0 if self.since is None else max(0, (time.monotonic() if now is None else now) - self.since))
    def toggle(self, now=None):
        now = time.monotonic() if now is None else now
        if self.running: self.kept, self.since = self.read(now), None
        else: self.since = now
