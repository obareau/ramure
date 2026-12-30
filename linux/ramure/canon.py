"""Les fiches Markdown du canon. Ramure les lit, jamais ne les écrit."""
import difflib
import hashlib
import os
import re
import threading
import zlib
from pathlib import Path

from PyQt6.QtCore import QObject, pyqtSignal

from .model import Canon, fold, lines
from .prefs import prefs

SKIP = {"index", "readme", "changelog", "claude", "license"}


def values(s):
    """Valeurs d'une ligne YAML simple : guillemets, liste entre crochets, [[lien|texte]], commentaire."""
    out, now, quote, last, t = [], "", None, " ", s.strip()
    many = t.startswith("[") and not t.startswith("[[")
    def push():
        nonlocal now
        v = now.strip()
        if v.startswith("[[") and "]]" in v: v = v[2:v.index("]]")].split("|")[0]
        if v: out.append(v)
        now = ""
    for c in t[1:] if many else t:
        if quote:
            if c == quote: quote = None
            else: now += c
        elif c == '"' or (c == "'" and not now.strip()): quote = c
        elif c == "#" and last == " ": break
        elif many and c == ",": push()
        elif many and c == "]" and ("[[" not in now or now.endswith("]]")): break
        else: now += c
        last = c
    push()
    return out


class Card:
    def __init__(self, path, file, stamp, raw):
        self.path, self.file, self.stamp, self.front = path, file, stamp, {}
        l = [x.strip() for x in lines(raw)]
        body, kept = l, []
        if l[0] == "---" and "---" in l[1:]:
            end, key = l.index("---", 1), ""
            body = l[end + 1:]
            for x in l[1:end]:
                if not x or x.startswith("#"): continue
                if x.startswith("- "):
                    if key: self.front.setdefault(key, []).extend(values(x[2:]))
                elif ":" in x:
                    k, v = x.split(":", 1)
                    key = fold(k)
                    self.front[key] = values(v)
                # Une date de révision qui bouge seule n'est pas un changement du canon.
                if not key.startswith("date"): kept.append(x)
        self.text = "\n".join(kept + [""] + [x for x in body if x])
        self.mark = hashlib.sha256(self.text.encode()).hexdigest()[:16]
        stem = Path(path).stem
        self.name = next((", ".join(self.front[k]) for k in ("name", "titre", "title") if self.front.get(k)), stem)
        self.names = [self.name, stem] + self.front.get("aliases", [])
        def first(*k): return next((self.front[x][0] for x in k if self.front.get(x)), "")
        self.status, self.kind, self.definition = first("statut", "status"), first("type"), ", ".join(self.front.get("definition", []))

    @property
    def link(self):
        # Deflate nu : ce qu'écrit et relit la version Mac.
        z = zlib.compressobj(wbits=-15)
        return Canon(self.path, self.mark, z.compress(self.text.encode()) + z.flush())


class State:
    """ok, draft, changed, clash, missing, unknown ; `what` précise le statut ou les contradictions."""
    def __init__(self, kind, what=None): self.kind, self.what = kind, what
    @property
    def off(self): return self.kind in ("changed", "clash", "missing")
    def __eq__(self, o): return isinstance(o, State) and (self.kind, self.what) == (o.kind, o.what)


class Library:
    def __init__(self): self.cards, self._names, self._stems = {}, {}, {}

    @staticmethod
    def scan(root, old=None):
        """Lit le dossier. Une fiche inchangée depuis `old` n'est pas relue. Les dossiers en « . » ou « _ » ne sont pas du canon."""
        base = os.path.realpath(root)
        try: os.listdir(base)
        except OSError: return None
        lib = Library()
        for d, dirs, files in os.walk(base):
            dirs[:] = sorted(x for x in dirs if x[0] not in "._")
            for f in sorted(files):
                stem, ext = os.path.splitext(f)
                if f.startswith(".") or ext.lower() != ".md" or stem.lower() in SKIP: continue
                full = os.path.join(d, f)
                path = os.path.relpath(full, base).replace(os.sep, "/")
                try:
                    s = os.stat(full)
                    if s.st_size >= 2_000_000: continue
                    c = old.cards.get(path) if old else None
                    if not c or c.stamp != s.st_mtime_ns or c.file != full: c = Card(path, full, s.st_mtime_ns, Path(full).read_bytes().decode("utf-8", "replace"))
                    lib._add(c)
                except OSError: continue
        return lib

    def _add(self, c):
        self.cards[c.path] = c
        self._stems.setdefault(Path(c.path).stem.lower(), set()).add(c.path)
        for n in c.names:
            if fold(n): self._names.setdefault(fold(n), set()).add(c.path)
    def _only(self, s): return self.cards[next(iter(s))] if s and len(s) == 1 else None

    def card(self, l):
        """La fiche liée, même rangée ailleurs depuis, si une seule porte ce nom de fichier."""
        return self.cards.get(l.path) or self._only(self._stems.get(Path(l.path).stem.lower()))
    def named(self, s): return self._only(self._names.get(fold(s)))
    def search(self, q):
        q = fold(q)
        def rank(c):
            n = [fold(x) for x in c.names]
            return 3 if not q else 0 if q in n else 1 if any(x.startswith(q) for x in n) else 2 if any(q in x for x in n) else 3 if q in fold(c.path) else None
        l = [(rank(c), c.name.lower(), c.path, c) for c in self.cards.values()]
        return [x[3] for x in sorted((x for x in l if x[0] is not None), key=lambda x: x[:3])]

    def clashes(self, i, c):
        """Attributs de l'idée que l'en-tête de la fiche contredit."""
        def same(x, y):
            a = self.named(x)
            return fold(x) == fold(y) or bool(a and a is self.named(y))
        out = []
        for a in i.attributes:
            k = fold(a.name)
            there, mine = c.front.get(k), [x.strip() for x in a.value.split(",") if x.strip()]
            if k.startswith("date") or not there or not mine or any(same(t, a.value) for t in there): continue
            if not all(any(same(t, m) for t in there) for m in mine): out.append(f"{a.name} : « {a.value} » ici, « {', '.join(there)} » dans la fiche")
        return out

    def state(self, i):
        if not i.canon: return None
        c = self.card(i.canon)
        if not c: return State("missing")
        k = self.clashes(i, c)
        if k: return State("clash", k)
        if c.mark != i.canon.mark: return State("changed")
        s = fold(c.status)
        return State("ok") if not s or s.startswith("canon") or s in ("final", "actif") else State("draft", c.status)

    @staticmethod
    def difference(l, c):
        """Ce qui a changé depuis la dernière lecture : [(partie ?, ligne)]."""
        try: a = zlib.decompress(l.seen, -15).decode("utf-8", "replace").split("\n")
        except (zlib.error, TypeError): return None
        b, out = c.text.split("\n"), []
        for op, i, j, k, n in difflib.SequenceMatcher(None, a, b, False).get_opcodes():
            if op != "equal": out += [(True, x) for x in a[i:j] if x] + [(False, x) for x in b[k:n] if x]
        return out


class _Vault(QObject):
    """Le dossier choisi, commun à toutes les cartes, relu quand on revient dans Ramure."""
    ready = pyqtSignal()
    _done = pyqtSignal(object, object, object)
    def __init__(self):
        super().__init__()
        self.library = None
        self._done.connect(self._take)
    @property
    def root(self): return prefs.get("canon") or None
    def choose(self, path):
        prefs.set("canon", path)
        self.library = None
    def reload(self, then=None):
        r, old = self.root, self.library
        if r: threading.Thread(target=lambda: self._done.emit(r, Library.scan(r, old), then), daemon=True).start()
    def _take(self, r, lib, then):
        if self.root != r: return
        self.library = lib
        self.ready.emit()
        if then: then()
    def state(self, i):
        if not i.canon: return None
        return (self.library.state(i) if self.library else None) or State("unknown")


vault = _Vault()
