"""Réglages, dans ~/.config/Ramure."""
from PyQt6.QtCore import QSettings


class Prefs:
    def __init__(self): self._s, self._mem = None, None
    @property
    def store(self):
        if self._s is None: self._s = QSettings("Ramure", "ramure")
        return self._s
    def volatile(self): self._mem = {}
    def get(self, k, default=""): return self._mem.get(k, default) if self._mem is not None else self.store.value(k, default)
    def set(self, k, v):
        if self._mem is not None: self._mem[k] = v
        else: self.store.setValue(k, v)
    def on(self, k): return self.get(k, False) in (True, "true", 1, "1")
    def flip(self, k): self.set(k, not self.on(k))


prefs = Prefs()
