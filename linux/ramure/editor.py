"""L'état d'un document ouvert : la carte, l'idée choisie, et de quoi annuler."""
from .model import Idea, MindMap


def nothing(*_): pass


class Editor:
    def __init__(self):
        self.map = MindMap(Idea("Idée centrale"))
        self.selection, self.others = self.map.root.id, []
        # `finish_typing` range la saisie en cours (texte ou note) avant toute autre action.
        self.changed = self.selected = self.finish_typing = nothing
        self._base, self._marked, self._undo, self._redo, self._saved = None, False, [], [], self.map

    @property
    def chosen(self): return [i for i in self.others if i != self.selection and self.map.find(i)] + [self.selection]
    @property
    def current(self): return self.map.find(self.selection) or self.map.root
    @property
    def typing(self): return self._base is not None
    @property
    def modified(self): return self._saved is not self.map
    def saved(self): self._saved = self.map
    def dirty(self): self._saved = None

    def load(self, m):
        self._base, self._marked, self._undo, self._redo = None, False, [], []
        self.map, self.selection, self.others = m, m.root.id, []
        self.saved()
        self.changed()

    def select(self, id):
        if id == self.selection and not self.others: return
        self.finish_typing()
        if not self.map.find(id): return
        self.selection, self.others = id, []
        self.selected()

    def toggle(self, id):
        """Ajoute une idée au choix, ou l'en retire."""
        self.finish_typing()
        c = self.chosen
        if id not in c: c.append(id)
        elif len(c) > 1: c.remove(id)
        else: return
        self.choose(c)

    def choose(self, ids):
        if not ids: return
        self.finish_typing()
        self.selection, self.others = ids[-1], list(ids[:-1])
        self.selected()

    # une modification = une étape annulable

    def perform(self, name, f, select=None):
        self.finish_typing()
        m = self.map.copy()
        f(m)
        m.prune()
        if m != self.map: self._swap(m, select or self.selection, [] if select else self.others, name)

    def set(self, name, id, **k):
        """Change des champs d'une idée."""
        def go(m): m.find(id).__dict__.update(k)
        self.perform(name, go)

    def all(self, name, f):
        """Applique `f` à toutes les idées choisies."""
        ids = self.chosen
        def go(m):
            for i in ids: f(m.find(i))
        self.perform(name, go)

    def _state(self, name): return self.map, self.selection, self.others, name

    def _swap(self, m, sel, others, name):
        self._undo.append(self._state(name))
        del self._undo[:-300]
        self._redo = []
        self._show(m, sel, others)

    def _show(self, m, sel, others):
        self.map, self.selection = m, sel
        self.selection = self._visible(sel)
        self.others = [i for i in others if m.find(i) and self._visible(i) == i]
        self.changed()

    def _visible(self, id):
        """Si l'idée est cachée ou partie, la première encore visible au-dessus."""
        path = self.map.root.path(id)
        return next((p for p in path[:-1] if self.map.find(p).folded), id) if path else self.map.root.id

    @property
    def undo_name(self): return self._undo[-1][3] if self._undo else None
    @property
    def redo_name(self): return self._redo[-1][3] if self._redo else None
    def undo(self): self._back(self._undo, self._redo)
    def redo(self): self._back(self._redo, self._undo)
    def _back(self, a, b):
        self.finish_typing()
        if not a: return
        m, sel, others, name = a.pop()
        b.append(self._state(name))
        self._show(m, sel, others)

    # saisie : beaucoup de frappes, une seule étape annulable

    def begin_typing(self):
        if not self._base: self._base, self._marked = (self.map, self.selection, self.others), False

    def type(self, f, select=None):
        self.begin_typing()
        # L'historique garde les cartes telles quelles : on écrit dans une copie.
        if not self._marked: self.map, self._marked = self.map.copy(), True
        f(self.map)
        if select: self.selection, self.others = select, []
        self.changed()

    def end_typing(self, name, keep=True):
        if not self._base: return
        old, self._base = self._base, None
        typed = self.map, self.selection, self.others
        self.map, self.selection, self.others = old
        if keep and typed[0] != old[0]: self._swap(*typed, name)
        else: self.changed()
