"""Empêche l'écran de s'éteindre pendant l'antenne ou un récit."""
from .system import WINDOWS


class _Linux:
    """Par le bureau."""
    NAME, PATH = "org.freedesktop.ScreenSaver", "/org/freedesktop/ScreenSaver"
    def __init__(self, why): self.why, self.cookie = why, None
    def start(self):
        if self.cookie is not None: return
        from PyQt6.QtDBus import QDBusConnection, QDBusInterface, QDBusMessage
        r = QDBusInterface(self.NAME, self.PATH, self.NAME, QDBusConnection.sessionBus()).call("Inhibit", "Ramure", self.why)
        if r.type() == QDBusMessage.MessageType.ReplyMessage and r.arguments(): self.cookie = r.arguments()[0]
    def stop(self):
        if self.cookie is None: return
        # PyQt enverrait un entier signé ; le bureau attend un uint32.
        from PyQt6.QtCore import QMetaType
        from PyQt6.QtDBus import QDBusArgument, QDBusConnection, QDBusMessage
        a, c = QDBusArgument(), self.cookie
        self.cookie = None
        a.add(c, QMetaType.Type.UInt.value)
        m = QDBusMessage.createMethodCall(self.NAME, self.PATH, self.NAME, "UnInhibit")
        m.setArguments([a])
        QDBusConnection.sessionBus().call(m)


class _Windows:
    """Un seul état pour toute l'app : il tient tant que quelqu'un le demande."""
    CONTINUOUS, SYSTEM, DISPLAY = 0x80000000, 1, 2
    holders = set()
    def __init__(self, why): self.why = why
    def start(self): self.holders.add(id(self)); self._tell()
    def stop(self): self.holders.discard(id(self)); self._tell()
    def _tell(self):
        import ctypes
        ctypes.windll.kernel32.SetThreadExecutionState(ctypes.c_uint32(self.CONTINUOUS | (self.SYSTEM | self.DISPLAY if self.holders else 0)))


Awake = _Windows if WINDOWS else _Linux
