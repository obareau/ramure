"""Dés, pièces, tables aléatoires, jauges, combat, journal."""
import random
import re
from dataclasses import dataclass
from datetime import datetime

from .model import fold

rng = random.SystemRandom()
FORM = re.compile(r"(?<![^\W_])(\d{0,2})d(\d{1,4}|%)(?:\s*([+\-−])\s*(\d{1,3}))?(?![^\W_])", re.I)
RANGE = re.compile(r"\s*(\d{1,3})(?:\s*(?:-|–|—|à)\s*(\d{1,3}))?(?!\d)")


@dataclass(frozen=True)
class Dice:
    count: int
    sides: int
    mod: int = 0
    @property
    def low(self): return self.count + self.mod
    @property
    def high(self): return self.count * self.sides + self.mod
    @property
    def text(self): return (str(self.count) if self.count > 1 else "") + f"d{self.sides}" + ("" if not self.mod else f"+{self.mod}" if self.mod > 0 else f"−{-self.mod}")
    def roll(self): return [rng.randint(1, self.sides) for _ in range(self.count)]
    @staticmethod
    def find(s):
        """Le premier dé écrit dans un texte."""
        m = FORM.search(s)
        if not m: return None
        c, f, a = int(m[1] or 1), 100 if m[2] == "%" else int(m[2]), int(m[4] or 0)
        return Dice(c, f, a if m[3] in (None, "+") else -a) if c > 0 and 2 <= f <= 1000 else None


@dataclass
class Throw:
    """Un lancer, et l'idée qu'il désigne s'il y en a une. `edge` : avantage (1) ou désavantage (−1)."""
    dice: Dice
    faces: list
    target: str = None
    edge: int = 0
    coin: bool = False

    @property
    def total(self): return (max(self.faces) if self.edge > 0 else min(self.faces) if self.edge < 0 else sum(self.faces)) + self.dice.mod
    @staticmethod
    def side(n): return "Pile" if n == 1 else "Face"
    @property
    def title(self): return "Pile ou face" if self.coin else self.dice.text + (" avantage" if self.edge > 0 else " désavantage" if self.edge < 0 else "")
    def line(self, name): return (self.side(self.total) if self.coin else f"{self.title} → {self.total}") + ("" if not name else f" → {name}" if self.coin else f"  {name}")
    @property
    def detail(self):
        if len(self.faces) == 1 and not self.dice.mod: return ""
        m = self.dice.mod
        return (" ou " if self.edge else " + ").join(map(str, self.faces)) + ("" if not m else f" + {m}" if m > 0 else f" − {-m}")

    @staticmethod
    def ranges(kids):
        """Table aléatoire : « 1-3 : gobelins », « 4 : ogre »… seulement si les nombres se suivent sans trou."""
        if len(kids) < 2: return None
        out = []
        for k in kids:
            m = RANGE.match(k.text)
            if not m: return None
            # Sur une table en d100, « 00 » se lit 100.
            a = 100 if m[1] == "00" else int(m[1])
            b = a if m[2] is None else 100 if m[2] == "00" else int(m[2])
            if a > b or (out and a != out[-1][1] + 1): return None
            out.append((a, b))
        return out

    @staticmethod
    def free(d, edge=0):
        one = Dice(1, d.sides, d.mod)
        return Throw(one, one.roll() + one.roll(), edge=edge) if edge else Throw(d, d.roll())
    @staticmethod
    def flip(two=()):
        n = rng.randint(1, 2)
        return Throw(Dice(1, 2), [n], two[n - 1].id if len(two) == 2 else None, coin=True)

    @staticmethod
    def of(i):
        """Tire parmi les enfants ; sans enfant, lance le dé écrit dans l'idée, sinon un d20. Une idée faite est déjà sortie."""
        # Le résumé d'une accolade conclut un choix, il n'en est pas un.
        kids, written = [k for k in i.children if not k.gathers], Dice.find(i.text) or Dice.find(i.detail)
        if not kids: return Throw.free(written or Dice(1, 20))
        left = [k for k in kids if not k.done]
        if not left: return None
        r = Throw.ranges(kids)
        if r:
            low, high = r[0][0], r[-1][1]
            d = written if written and (written.low, written.high) == (low, high) else Dice(1, high) if low == 1 and high > 1 else None
            for _ in range(5000 if d else 0):
                t = Throw(d, d.roll())
                k = next((n for n, (a, b) in enumerate(r) if a <= t.total <= b), None)
                if k is not None and not kids[k].done:
                    t.target = kids[k].id
                    return t
        return Throw.among(left)

    @staticmethod
    def among(kids):
        """Chances égales, ou selon l'attribut « poids ». Entre deux idées à égalité, une pièce suffit."""
        def weight(k):
            a = next((a for a in k.attributes if a.name.lower() == "poids"), None)
            return min(100, max(0, int(a.value))) if a and re.fullmatch(r"[+-]?[0-9]+", a.value) else 1
        w = [weight(k) for k in kids]
        if w == [1, 1]: return Throw.flip(kids)
        if not sum(w): return None
        n = left = rng.randint(1, sum(w))
        for k, x in zip(kids, w):
            if left <= x: return Throw(Dice(1, sum(w)), [n], k.id)
            left -= x


class Gauge:
    """Jauge écrite dans un attribut : « PV : 12/20 »."""
    def __init__(self, now, top): self.now, self.top = now, top
    @staticmethod
    def read(s):
        m = re.fullmatch(r"\s*([0-9]{1,4})\s*/\s*([0-9]{1,4})\s*", s)
        return Gauge(int(m[1]), int(m[2])) if m and 0 < int(m[2]) >= int(m[1]) else None
    def moved(self, d): return f"{min(self.top, max(0, self.now + d))}/{self.top}"
    def told(self, s):
        """« -5 » retire, « +3 » ajoute, « 8 » fixe."""
        t = s.replace("−", "-").replace(" ", "")
        return self.moved(int(t) - (0 if t[0] in "+-" else self.now)) if re.fullmatch(r"[+-]?[0-9]{1,5}", t) else None


@dataclass
class Fighter:
    id: str
    score: int
    bonus: int = 0


class Combat:
    """Qui joue, dans quel ordre, à quel tour."""
    def __init__(self): self.order, self.at, self.round = [], 0, 1
    @property
    def now(self): return self.order[self.at].id if self.at < len(self.order) else None
    @property
    def queue(self): return self.order[self.at:] + self.order[:self.at]

    # « *PV » : l'étoile réserve l'attribut au MJ, elle ne change pas son sens.
    @staticmethod
    def name(a): return fold(a.name.replace("*", ""))
    @staticmethod
    def bonus(i):
        a = next((a for a in i.attributes if Combat.name(a) in ("init", "initiative")), None)
        t = a.value.replace("−", "-").replace(" ", "") if a else ""
        return int(t) if re.fullmatch(r"[+-]?[0-9]+", t) else 0
    @staticmethod
    def life(i):
        """Rang de la jauge de vie : PV, HP, Vie, sinon la première jauge."""
        g = [n for n, a in enumerate(i.attributes) if Gauge.read(a.value)]
        return next((n for n in g if Combat.name(i.attributes[n]) in ("pv", "hp", "vie", "points de vie")), g[0] if g else None)
    @staticmethod
    def down(i):
        k = Combat.life(i)
        return k is not None and Gauge.read(i.attributes[k].value).now == 0

    def enter(self, ideas):
        """d20 + leur attribut « Init ». Celui dont c'est le tour le garde."""
        fresh, here = not self.order, {f.id for f in self.order}
        self.order += [Fighter(i.id, rng.randint(1, 20) + self.bonus(i), self.bonus(i)) for i in ideas if i.id not in here]
        self._sort()
        if fresh: self.at = 0
    def _sort(self):
        who = self.now
        self.order.sort(key=lambda f: (-f.score, -f.bonus))
        self._point(who)
    def _point(self, who): self.at = next((n for n, f in enumerate(self.order) if f.id == who), 0)
    def set(self, id, score):
        for f in self.order:
            if f.id == id:
                f.score = score
                self._sort()
                return
    def next(self, up):
        """Au suivant encore debout. Faux s'il n'y a plus personne."""
        for _ in self.order:
            self.at += 1
            if self.at == len(self.order): self.at, self.round = 0, self.round + 1
            if up(self.now): return True
        return False
    def keep(self, there):
        """Oublie ceux que la carte n'a plus ; si c'était leur tour, il passe au suivant."""
        who = next((f.id for f in self.queue if there(f.id)), None)
        self.order = [f for f in self.order if there(f.id)]
        self._point(who)


class Journal:
    def __init__(self): self.lines = []
    def add(self, s): self.lines.append(f"{datetime.now():%H:%M}  {s}")
    @property
    def text(self): return "\n".join(self.lines)
