"""Empêche l'écran de s'éteindre pendant l'antenne ou un récit, par le bureau."""
from PyQt6.QtDBus import QDBusConnection, QDBusInterface, QDBusMessage

NAME, PATH = "org.freedesktop.ScreenSaver", "/org/freedesktop/ScreenSaver"


class Awake:
    def __init__(self, why): self.why, self.cookie = why, None
    def start(self):
        if self.cookie is not None: return
        r = QDBusInterface(NAME, PATH, NAME, QDBusConnection.sessionBus()).call("Inhibit", "Ramure", self.why)
        if r.type() == QDBusMessage.MessageType.ReplyMessage and r.arguments(): self.cookie = r.arguments()[0]
    def stop(self):
        if self.cookie is None: return
        # PyQt enverrait un entier signé ; le bureau attend un uint32.
        from PyQt6.QtCore import QMetaType
        from PyQt6.QtDBus import QDBusArgument
        a, c = QDBusArgument(), self.cookie
        self.cookie = None
        a.add(c, QMetaType.Type.UInt.value)
        m = QDBusMessage.createMethodCall(NAME, PATH, NAME, "UnInhibit")
        m.setArguments([a])
        QDBusConnection.sessionBus().call(m)
