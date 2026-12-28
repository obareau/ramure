"""La carte et ses idées. Mêmes règles et même fichier que la version Mac."""
import base64
import json
import re
import unicodedata
import uuid
from dataclasses import dataclass, field, replace

SHAPES = ("bare", "card", "rect", "capsule", "hexagon")
SIGNALS = ("audio", "cv", "gate", "midi")


class Failure(Exception):
    """Un fichier illisible, avec la raison en clair."""
    def __init__(self, why=None):
        super().__init__(f"Ce fichier n'a pas pu être lu : {why}" if why else "Ce fichier ne contient aucune idée.")


def new_id(): return str(uuid.uuid4()).upper()
def valid_id(s):
    try: return str(uuid.UUID(s)).upper()
    except (ValueError, AttributeError, TypeError): return None
def lines(s): return re.split("\r\n|[\n\r\u0085\u2028\u2029]", s)
def flat(s): return " ".join(lines(s))
def bare(s):
    """Sans accent ni majuscule."""
    return "".join(c for c in unicodedata.normalize("NFD", s) if not unicodedata.combining(c)).casefold()
def fold(s): return " ".join(re.split(r"[\s\-_]+", bare(s).replace("’", "'"))).strip()
def natural(s): return [(0, int(p), "") if p.isdecimal() else (1, 0, p) for p in re.split(r"(\d+)", bare(s)) if p]
def b64(d): return base64.b64encode(d).decode()
def num(v): return int(v) if float(v).is_integer() else v


@dataclass(frozen=True)
class Look:
    """L'habit d'une idée. Un champ vide laisse décider le style, puis la carte."""
    ink: str = None
    fill: str = None
    edge: str = None
    shape: str = None
    bold: bool = None
    italic: bool = None
    size: float = None

    @property
    def empty(self): return self == NAKED
    def over(self, b): return Look(*(x if x is not None else y for x, y in zip(self.items(), b.items())))
    def items(self): return (self.ink, self.fill, self.edge, self.shape, self.bold, self.italic, self.size)
    def set(self, **k): return replace(self, **k)
    def json(self): return {k: v for k, v in self.__dict__.items() if v is not None}
    @staticmethod
    def read(d):
        k = {n: d.get(n) for n in LOOK_KEYS}
        for n in ("ink", "fill", "edge"): _want(k[n], str)
        for n in ("bold", "italic"): _want(k[n], bool)
        if _want(k["shape"], str) not in (None, *SHAPES): raise ValueError("forme inconnue")
        if k["size"] is not None: k["size"] = float(k["size"])
        return Look(**k)


LOOK_KEYS = ("ink", "fill", "edge", "shape", "bold", "italic", "size")
NAKED = Look()


@dataclass(frozen=True)
class Picture:
    id: str
    width: float
    height: float
    def json(self): return dict(self.__dict__)


@dataclass(frozen=True)
class Sound:
    """Un fichier son lié à une idée. `mark` est le signet du Mac : inutile ici, gardé pour lui."""
    path: str
    name: str
    seconds: float
    mark: str = None
    wave: bytes = None
    def json(self):
        d = {"path": self.path, "name": self.name, "seconds": self.seconds}
        if self.mark is not None: d["mark"] = self.mark
        if self.wave is not None: d["wave"] = b64(self.wave)
        return d
    @staticmethod
    def read(d): return Sound(str(d["path"]), str(d["name"]), float(d["seconds"]), d.get("mark"), base64.b64decode(d["wave"]) if d.get("wave") is not None else None)


@dataclass(frozen=True)
class Attribute:
    name: str
    value: str = ""
    def json(self): return dict(self.__dict__)


@dataclass(frozen=True)
class NamedStyle:
    name: str
    look: Look
    def json(self): return {"name": self.name, "look": self.look.json()}


@dataclass(frozen=True)
class Canon:
    """Lien vers une fiche du canon, et ce qu'elle disait à la dernière lecture."""
    path: str
    mark: str
    seen: bytes = None
    def json(self):
        d = {"path": self.path, "mark": self.mark}
        if self.seen is not None: d["seen"] = b64(self.seen)
        return d
    @staticmethod
    def read(d): return Canon(str(d["path"]), str(d["mark"]), base64.b64decode(d["seen"]) if d.get("seen") is not None else None)


@dataclass(frozen=True)
class Spot:
    """Place choisie à la main, mesurée depuis le centre du parent. `x` vise le bord tourné vers lui."""
    x: float
    y: float
    left: bool
    @property
    def sane(self): return abs(self.x) < 100_000 and abs(self.y) < 100_000
    def json(self): return {"x": self.x, "y": self.y, "left": self.left}
    @staticmethod
    def of(f, p):
        left = f.center().x() < p.center().x()
        return Spot(float(round((f.right() if left else f.left()) - p.center().x())), float(round(f.center().y() - p.center().y())), left)


@dataclass
class Arrow:
    """Flèche entre deux idées, hors de l'arbre ; avec `kind`, un câble de patch."""
    frm: str
    to: str
    label: str = ""
    both: bool = False
    color: str = None
    kind: str = None
    plug: str = None
    socket: str = None
    id: str = field(default_factory=new_id)

    def copy(self): return replace(self)
    def json(self):
        d = {"id": self.id, "from": self.frm, "to": self.to, "label": self.label, "both": self.both}
        for k in ("color", "kind", "plug", "socket"):
            if getattr(self, k) is not None: d[k] = getattr(self, k)
        return d
    @staticmethod
    def read(d):
        a, b, i = valid_id(d["from"]), valid_id(d["to"]), valid_id(d.get("id") or new_id())
        if not (a and b and i) or d.get("kind") not in (None, *SIGNALS): raise ValueError("flèche")
        return Arrow(a, b, _want(d.get("label"), str) or "", bool(d.get("both")), _want(d.get("color"), str), d.get("kind"), _want(d.get("plug"), str), _want(d.get("socket"), str), i)


def _want(v, t):
    if v is not None and not isinstance(v, t): raise ValueError(f"{t.__name__} attendu")
    return v


@dataclass
class Idea:
    """Une idée et tout ce qui en part."""
    text: str = ""
    children: list = field(default_factory=list)
    note: str = ""
    link: str = ""
    lamp: bool = False
    done: bool = False
    secret: bool = False
    folded: bool = False
    side: int = None
    detail: str = ""
    icons: list = field(default_factory=list)
    attributes: list = field(default_factory=list)
    picture: Picture = None
    sound: Sound = None
    seconds: float = None
    cloud: str = None
    style: str = None
    look: Look = NAKED
    gathers: list = field(default_factory=list)
    spot: Spot = None
    canon: Canon = None
    id: str = field(default_factory=new_id)

    @property
    def time(self): return self.seconds if self.seconds is not None else self.sound.seconds if self.sound else None

    def shallow(self):
        c = object.__new__(Idea)
        c.__dict__.update(self.__dict__)
        return c
    def copy(self):
        c = self.shallow()
        c.children = [k.copy() for k in self.children]
        if c.icons: c.icons = list(c.icons)
        else: c.icons = []
        c.attributes = list(c.attributes)
        c.gathers = list(c.gathers)
        return c

    @staticmethod
    def read(d):
        if not isinstance(d, dict): raise ValueError("idée")
        i = Idea(id=valid_id(d["id"]) if d.get("id") is not None else new_id())
        if not i.id: raise ValueError("identifiant")
        for k in ("text", "note", "link", "detail"): setattr(i, k, _want(d.get(k), str) or "")
        for k in ("lamp", "done", "secret", "folded"): setattr(i, k, bool(_want(d.get(k), bool)))
        for k in ("cloud", "style"): setattr(i, k, _want(d.get(k), str))
        i.side = _want(d.get("side"), int)
        i.children = [Idea.read(k) for k in d.get("children") or []]
        i.icons = [str(k) for k in d.get("icons") or []]
        i.attributes = [Attribute(str(a["name"]), str(a["value"])) for a in d.get("attributes") or []]
        if d.get("picture"): i.picture = Picture(str(d["picture"]["id"]), float(d["picture"]["width"]), float(d["picture"]["height"]))
        if d.get("sound"): i.sound = Sound.read(d["sound"])
        if d.get("seconds") is not None and 0 < float(d["seconds"]) <= 86400: i.seconds = float(d["seconds"])
        if d.get("look"): i.look = Look.read(d["look"])
        if d.get("canon"): i.canon = Canon.read(d["canon"])
        i.gathers = [k for k in map(valid_id, d.get("gathers") or []) if k]
        if d.get("spot"):
            s = Spot(float(d["spot"]["x"]), float(d["spot"]["y"]), bool(d["spot"]["left"]))
            if s.sane: i.spot = s
        return i

    def json(self):
        d = {"id": self.id, "text": self.text}
        for k in ("note", "link", "lamp", "done", "secret", "folded", "detail", "icons", "gathers"):
            if getattr(self, k): d[k] = getattr(self, k)
        for k in ("side", "seconds", "cloud", "style"):
            if getattr(self, k) is not None: d[k] = getattr(self, k)
        for k in ("picture", "sound", "canon", "spot"):
            if getattr(self, k) is not None: d[k] = getattr(self, k).json()
        if self.attributes: d["attributes"] = [a.json() for a in self.attributes]
        if not self.look.empty: d["look"] = self.look.json()
        if self.children: d["children"] = [k.json() for k in self.children]
        return d

    # parcours

    def walk(self, depth=0):
        """Toutes les idées, parents d'abord : (idée, profondeur). Les enfants ne sont lus qu'après la visite."""
        yield self, depth
        for k in self.children: yield from k.walk(depth + 1)
    def all(self): return (i for i, _ in self.walk())
    @property
    def count(self): return 1 + sum(k.count for k in self.children)
    def find(self, id):
        if self.id == id: return self
        for k in self.children:
            f = k.find(id)
            if f: return f
        return None
    def path(self, id):
        """Identifiants du sommet jusqu'à `id`, compris ; liste vide s'il n'y est pas."""
        if self.id == id: return [id]
        for k in self.children:
            p = k.path(id)
            if p: return [self.id] + p
        return []
    def remove(self, id):
        for n, k in enumerate(self.children):
            if k.id == id: return self.children.pop(n)
            r = k.remove(id)
            if r: return r
        return None

    def sort_children(self):
        """Par ordre alphabétique. Une accolade reste entière : ses idées se trient entre elles."""
        def order(kids, braces):
            rest, units = list(kids), []
            for b in braces:
                if any(o.id != b.id and set(b.gathers) < set(o.gathers) for o in braces): continue
                inside = [k for k in rest if k.id in b.gathers]
                if not inside: units.append([b]); continue
                rest = [k for k in rest if k.id not in b.gathers]
                units.append(order(inside, [o for o in braces if o.id != b.id and set(o.gathers) <= set(b.gathers)]) + [b])
            units += [[k] for k in rest]
            return [k for u in sorted(units, key=lambda u: natural(u[0].text)) for k in u]
        self.children = order([k for k in self.children if not k.gathers], [k for k in self.children if k.gathers])

    def filtered(self, keep):
        """Ne garde que `keep` et les idées qui y mènent."""
        kids = [f for f in (k.filtered(keep) for k in self.children) if f]
        if self.id not in keep and not kids: return None
        c = self.shallow()
        c.children = kids
        if kids: c.folded = False
        return c


@dataclass
class Clip:
    """Un morceau de carte à copier : idées, images, flèches entre elles."""
    ideas: list
    images: dict = field(default_factory=dict)
    arrows: list = field(default_factory=list)
    styles: list = field(default_factory=list)

    def fresh(self):
        """Identifiants neufs partout, flèches comprises."""
        ideas, new = [i.copy() for i in self.ideas], {}
        for i in ideas:
            for k in i.all():
                new[k.id] = n = new_id()
                k.id = n
        for i in ideas:
            for k in i.all():
                if k.link.startswith("#") and valid_id(k.link[1:]) in new: k.link = "#" + new[valid_id(k.link[1:])]
                k.gathers = [new[g] for g in k.gathers if g in new]
        arrows = [replace(a, id=new_id(), frm=new[a.frm], to=new[a.to]) for a in self.arrows if a.frm in new and a.to in new]
        return Clip(ideas, dict(self.images), arrows, list(self.styles))

    def dump(self):
        return json.dumps({"ideas": [i.json() for i in self.ideas], "images": {k: b64(v) for k, v in self.images.items()},
                           "arrows": [a.json() for a in self.arrows], "styles": [s.json() for s in self.styles]}).encode()
    @staticmethod
    def load(raw):
        d = json.loads(raw)
        return Clip([Idea.read(i) for i in d["ideas"]], {k: base64.b64decode(v) for k, v in d.get("images", {}).items()},
                    [Arrow.read(a) for a in d.get("arrows", [])], [NamedStyle(s["name"], Look.read(s["look"])) for s in d.get("styles", [])])


@dataclass
class MindMap:
    root: Idea
    arrows: list = field(default_factory=list)
    images: dict = field(default_factory=dict)
    styles: list = field(default_factory=list)
    levels: list = field(default_factory=list)
    two_sided: bool = True

    CURRENT = 8
    LEVELS = ("centre", "branches", "idées", "détails")
    INBOX = "À ranger"

    def __post_init__(self): self.normalize()

    def shallow(self):
        c = object.__new__(MindMap)
        c.__dict__.update(self.__dict__)
        return c
    def copy(self):
        c = self.shallow()
        c.root = self.root.copy()
        c.arrows = [a.copy() for a in self.arrows]
        c.images, c.styles, c.levels = dict(self.images), list(self.styles), list(self.levels)
        return c

    @staticmethod
    def load(raw):
        try:
            d = json.loads(raw)
            v = d.get("version") or 1
            # Un fichier plus récent que l'app perdrait des données à l'enregistrement : on refuse.
            if v > MindMap.CURRENT: raise Failure("il vient d'une version plus récente de Ramure")
            two = d.get("twoSided")
            return MindMap(Idea.read(d["root"]), [Arrow.read(a) for a in d.get("arrows") or []],
                           {k: base64.b64decode(x) for k, x in (d.get("images") or {}).items()},
                           [NamedStyle(str(s["name"]), Look.read(s["look"])) for s in d.get("styles") or []],
                           [Look.read(x) for x in (d.get("levels") or [])[:4]], True if two is None else bool(two))
        except Failure: raise
        except (ValueError, KeyError, TypeError, AttributeError, RecursionError): raise Failure("ce n'est pas une carte Ramure valide") from None

    def dump(self):
        d = {"version": self.CURRENT, "root": self.root.json(), "arrows": [a.json() for a in self.arrows], "images": {k: b64(v) for k, v in self.images.items()},
             "styles": [s.json() for s in self.styles], "levels": [x.json() for x in self.levels], "twoSided": self.two_sided}
        return json.dumps(d, ensure_ascii=False, indent=2, sort_keys=True).encode()

    def normalize(self):
        """Identifiants uniques, et un côté pour chaque branche principale."""
        seen, root = set(), self.root
        for i, depth in root.walk():
            if i.id in seen: i.id = new_id()
            seen.add(i.id)
            if depth != 1: i.side = None
            elif i.side is not None: i.side = -1 if i.side < 0 else 1
        root.folded = False
        if any(k.side is None for k in root.children):
            # Sens de lecture : la première moitié à droite, le reste à gauche.
            total, before = root.count - 1, 0
            for n, k in enumerate(root.children):
                c = k.count
                if k.side is None: k.side = 1 if before * 2 + c <= total or n == 0 else -1
                before += c
        self.tidy()

    def prune(self):
        """Retire les flèches sans bout et les images que plus personne n'affiche."""
        self.tidy()
        if not self.arrows and not self.images: return
        ids, used = set(), set()
        for i in self.root.all():
            ids.add(i.id)
            if i.picture: used.add(i.picture.id)
        self.arrows = [a for a in self.arrows if (a.frm != a.to or a.kind) and a.frm in ids and a.to in ids]
        self.images = {k: v for k, v in self.images.items() if k in used}

    def find(self, id): return self.root.find(id)
    def arrow(self, id): return next((a for a in self.arrows if a.id == id), None)

    # voile

    @property
    def secrets(self):
        def go(i): return sum(k.count if k.secret else go(k) for k in i.children)
        return go(self.root)
    def veiled(self, id): return any(self.find(p).secret for p in self.root.path(id)[1:])
    def unveil(self, id):
        """Dévoile une idée et sa branche. Un parent voilé apparaît aussi, mais ses autres enfants restent voilés."""
        path = self.root.path(id)
        for k, p in enumerate(path):
            i = self.find(p)
            if not i.secret: continue
            i.secret = False
            if k + 1 < len(path):
                for c in i.children: c.secret = True

    def for_players(self):
        """La carte telle que les joueurs peuvent la voir : ni idées voilées, ni notes, ni sons, ni durées, ni attributs à étoile."""
        m = self.copy()
        m.root.secret = False
        for i in m.root.all():
            i.children = [k for k in i.children if not k.secret]
            i.attributes = [a for a in i.attributes if not a.name.strip().startswith("*")]
            i.note, i.sound, i.canon, i.seconds = "", None, None, None
        ids, used = {"#" + i.id for i in m.root.all()}, {i.style for i in m.root.all()}
        for i in m.root.all():
            if i.link and i.link not in ids and not i.link.lower().startswith("http"): i.link = ""
        # Un style au nom parlant trahirait ce qu'il habille.
        m.styles = [s for s in m.styles if s.name in used]
        m.prune()
        return m

    # habits

    def level(self, depth):
        k = min(depth, 3)
        return self.levels[k] if k < len(self.levels) else NAKED
    def set_level(self, depth, look):
        k = min(depth, 3)
        while len(self.levels) <= k: self.levels.append(NAKED)
        self.levels[k] = look
        while self.levels and self.levels[-1].empty: self.levels.pop()
    def own(self, i):
        s = next((s for s in self.styles if s.name == i.style), None) if i.style is not None else None
        return i.look.over(s.look) if s else i.look
    def look(self, i, depth): return self.own(i).over(self.level(depth))

    # choix, copie

    def tops(self, chosen):
        """Les idées choisies sans celles qu'une autre emporte déjà, dans l'ordre de la carte."""
        out, chosen = [], set(chosen)
        def go(i):
            if i.id in chosen and i.id != self.root.id: out.append(i)
            else:
                for k in i.children: go(k)
        go(self.root)
        return out

    def clip(self, ideas):
        c, ids = Clip(list(ideas)), set()
        for i in ideas:
            for k in i.all():
                ids.add(k.id)
                if k.picture and k.picture.id in self.images: c.images[k.picture.id] = self.images[k.picture.id]
                if k.style and all(s.name != k.style for s in c.styles): c.styles += [s for s in self.styles if s.name == k.style]
        c.arrows = [a for a in self.arrows if a.frm in ids and a.to in ids]
        return c

    def paste(self, c, parent, at=None, side=None):
        self.images = {**c.images, **self.images}
        self.styles += [s for s in c.styles if all(o.name != s.name for o in self.styles)]
        for k, i in enumerate(c.ideas): self.insert(i, parent, None if at is None else at + k, side)
        self.arrows += c.arrows

    def renewed(self):
        """La même carte avec des identifiants neufs et les « fait » effacés."""
        c, m = self.clip([self.root]).fresh(), self.copy()
        m.root, m.arrows, m.images = c.ideas[0], c.arrows, c.images
        for i in m.root.all(): i.done = False
        return m

    # arbre

    @property
    def lighter(self):
        w = {1: 0, -1: 0}
        for k in self.root.children: w[k.side or 1] += k.count
        return 1 if w[1] <= w[-1] else -1
    def parent(self, id):
        p = self.root.path(id)
        return self.find(p[-2]) if len(p) > 1 else None

    def insert(self, idea, parent, at=None, side=None):
        p = self.find(parent)
        # Rangée ailleurs, elle reprend place dans la file.
        idea.spot = None
        idea.side = (side or self.lighter) if parent == self.root.id else None
        if p:
            n = len(p.children)
            p.children.insert(n if at is None else min(max(at, 0), n), idea)
            p.folded = False

    def move(self, id, parent, before=None, side=None):
        """Déplace une idée avec sa branche. Refuse de la ranger dans elle-même."""
        me = self.find(id)
        if id == self.root.id or before == id or not me or me.find(parent) or not self.find(parent): return False
        self.root.remove(id)
        at = next((n for n, k in enumerate(self.find(parent).children) if k.id == before), None) if before else None
        self.insert(me, parent, at, side or (me.side if parent == self.root.id else None))
        return True

    # accolades

    def tidy(self):
        """Chaque accolade couvre une suite d'idées sœurs du même côté ; son résumé se range juste après la dernière."""
        if not any(i.gathers for i in self.root.all()): return
        self.root.gathers = []
        for p in list(self.root.all()):
            if not any(k.gathers for k in p.children): continue
            plain, braces = [k for k in p.children if not k.gathers], []
            for n, i in enumerate(p.children):
                if not i.gathers: continue
                i.gathers = self._run(i.gathers, plain, i.side)
                if i.gathers: braces.append(i); continue
                # Plus personne à réunir : le résumé redevient une idée, là où il était.
                ids = [k.id for k in plain]
                nxt = next((k.id for k in p.children[n:] if k.id in ids), None)
                plain.insert(ids.index(nxt) if nxt else len(plain), i)
            for s in sorted(braces, key=lambda s: len(s.gathers)):
                at = next(n for n, k in enumerate(plain) if k.id == s.gathers[-1]) + 1
                while at < len(plain) and plain[at].gathers: at += 1
                plain.insert(at, s)
            p.children = plain

    @staticmethod
    def _run(ids, kids, side):
        """De la première à la dernière de `ids`, sans trou."""
        line, want = [k.id for k in kids if not k.gathers and k.side == side], set(ids)
        hit = [n for n, k in enumerate(line) if k in want]
        return line[hit[0]:hit[-1] + 1] if hit else []

    def gatherable(self, ids):
        """Ce que réunirait une accolade posée sur `ids` : (parent, idées couvertes), ou None si elle est impossible."""
        p = self.parent(ids[0]) if ids else None
        if not p: return None
        kids, want = {k.id: k for k in p.children}, []
        for i in ids:
            if i not in kids: return None
            want += kids[i].gathers or [i]
        side = kids[ids[0]].side
        if any(k.id in want and k.side != side for k in p.children): return None
        run = self._run(want, p.children, side)
        new = set(run)
        for b in p.children:
            if not b.gathers: continue
            old = set(b.gathers)
            if old == new or not (old.isdisjoint(new) or old <= new or new <= old): return None
        return (p, run) if run else None

    def _braces(self): return [(i.id, set(i.gathers)) for i in self.root.all() if i.gathers]

    def grouped(self, ids):
        """Une accolade dont toutes les idées sont choisies se déplace d'un bloc : son résumé les remplace."""
        out = list(ids)
        for b, members in sorted(self._braces(), key=lambda b: -len(b[1])):
            if not members <= set(out): continue
            at = next(n for n, k in enumerate(out) if k in members)
            out[at] = b
            out = [k for n, k in enumerate(out) if n == at or (k != b and k not in members)]
        return out

    def move_all(self, ids, parent, before=None, side=None):
        """Déplace plusieurs branches. Une accolade prise en entier emporte son résumé ; une idée qui s'en éloigne la quitte."""
        old, every = self._braces(), list(ids)
        every += [b for b, m in old if m <= set(ids) and b not in ids]
        for id in every:
            members = next((m for b, m in old if b == id), None)
            p = self.parent(id)
            if members and p and p.id == parent and members.isdisjoint(every): self.find(id).spot = None
            else: self.move(id, parent, before, side)
        gone, target = set(every), self.find(parent)
        kids = target.children if target else []
        for b, members in old:
            if members.isdisjoint(gone) or members <= gone: continue
            s = next((k for k in kids if k.id == b), None)
            at = next((n for n, k in enumerate(kids) if k.id in gone), None)
            if not s or at is None: continue
            def stays(i): return not i.gathers and i.side == s.side and i.id not in gone
            near = [next((k for k in reversed(kids[:at]) if stays(k)), None), next((k for k in kids[at:] if stays(k)), None)]
            if not any(k and k.id in members for k in near): s.gathers = [g for g in s.gathers if g not in gone]
        self.tidy()

    def _shift_brace(self, s, p, step):
        line, mine = [k.id for k in p.children if not k.gathers and k.side == s.side], set(s.gathers)
        hit = [n for n, k in enumerate(line) if k in mine]
        if not hit: return False
        n = hit[-1] + 1 if step > 0 else hit[0] - 1
        if not 0 <= n < len(line): return False
        others = [k for k in p.children if line[n] in k.gathers and mine.isdisjoint(k.gathers)]
        # Une accolade plus large qui contient la mienne mais pas la voisine en perdrait le fil : on s'arrête à son bord.
        if any(k.id != s.id and mine <= set(k.gathers) and line[n] not in k.gathers for k in p.children): return False
        hop = max(others, key=lambda k: len(k.gathers)).gathers if others else [line[n]]
        moving = [k for k in p.children if k.id in hop]
        p.children = [k for k in p.children if k.id not in hop]
        at = [n for n, k in enumerate(p.children) if k.id in mine]
        at = at[0] if step > 0 else at[-1] + 1
        p.children[at:at] = moving
        self.tidy()
        return True

    def shift(self, id, step):
        """Monte ou descend parmi les sœurs (du même côté, au premier niveau)."""
        p = self.parent(id)
        if not p: return False
        kids = p.children
        i = next(n for n, k in enumerate(kids) if k.id == id)
        if kids[i].gathers: return self._shift_brace(kids[i], p, step)
        j = i + step
        while 0 <= j < len(kids) and (kids[j].gathers or (self.two_sided and kids[j].side != kids[i].side)): j += step
        if not 0 <= j < len(kids): return False
        other = kids[j].id
        kids[i], kids[j] = kids[j], kids[i]
        # Passer par-dessus une idée du dehors fait sortir de l'accolade.
        for k in kids:
            if id in k.gathers and other not in k.gathers: k.gathers = [g for g in k.gathers if g != id]
        self.tidy()
        return True

    def promote(self, id):
        """Vers le centre : sœur de son parent ; au premier niveau, elle change de côté."""
        path = self.root.path(id)
        if len(path) < 2: return False
        if len(path) == 2:
            i = self.find(id)
            # Un résumé reste du côté de ce qu'il réunit.
            if not self.two_sided or i.gathers: return False
            i.side = -(i.side or 1)
            if i.spot: i.spot = Spot(-i.spot.x, i.spot.y, not i.spot.left)
            return True
        g = self.find(path[-3])
        n = next(n for n, k in enumerate(g.children) if k.id == path[-2])
        side = g.children[n].side
        self.insert(self.root.remove(id), g.id, n + 1, side)
        self.tidy()
        return True

    def demote(self, id):
        """Vers l'extérieur : l'idée se range sous la sœur qui la précède."""
        p = self.parent(id)
        if not p: return False
        i = next(n for n, k in enumerate(p.children) if k.id == id)
        above = [k for k in p.children[:i] if not k.gathers and (not self.two_sided or k.side == p.children[i].side)]
        if not above or not self.move(id, above[-1].id): return False
        self.tidy()
        return True

    def reveal(self, id):
        for p in self.root.path(id)[:-1]: self.find(p).folded = False
    def unfold(self, levels):
        for i, depth in self.root.walk(): i.folded = depth > 0 and depth >= levels and bool(i.children)

    # saisie éclair

    @property
    def inbox(self):
        return next((k.id for k in self.root.children if not k.gathers and bare(k.text.strip()) == bare(self.INBOX)), None)
    def capture(self, idea, under=None):
        """Range une idée notée à la volée : sous `under`, sinon dans « À ranger », créée au besoin. Une branche repliée le reste."""
        t = under if under and self.find(under) else self.inbox
        if not t:
            b = Idea(self.INBOX)
            self.insert(b, self.root.id)
            t = b.id
        shut = self.find(t).folded
        self.insert(idea, t)
        if shut: self.find(t).folded = True
