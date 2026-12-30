"""L'application : les fenêtres ouvertes, les fichiers récents, les brouillons, et une seule instance à la fois."""
import json
import os
import sys
from pathlib import Path

from PyQt6.QtCore import QEvent, QLibraryInfo, QObject, QTimer, QTranslator, QUrl, Qt
from PyQt6.QtGui import QColor, QDesktopServices, QIcon, QPalette
from PyQt6.QtNetwork import QLocalServer, QLocalSocket
from PyQt6.QtWidgets import QApplication, QFileDialog, QLineEdit, QMessageBox, QPlainTextEdit, QTextEdit

from . import VERSION, dialogs, flash, formats
from .canon import vault
from .model import Failure, Idea, MindMap, new_id
from .models import Shelf, write_file
from .prefs import prefs
from .system import APP, NAME, WINDOWS, command, fonts, let_front, prepare, shared, socket_path, state_dir
from .tour import tour
from .window import Window

OPEN = "Cartes et plans (*.ramure *.mm *.opml *.md *.markdown *.txt);;Carte Ramure (*.ramure);;Tous les fichiers (*)"


def dress(app):
    """Le même noir qu'à l'écran d'origine, quel que soit le thème du bureau."""
    app.setStyle("Fusion")
    # Apparu avec Qt 6.8 ; avant, la palette ci-dessous suffit presque partout.
    if hasattr(app.styleHints(), "setColorScheme"): app.styleHints().setColorScheme(Qt.ColorScheme.Dark)
    p, C, G = QPalette(), QPalette.ColorRole, QPalette.ColorGroup
    for roles, c in (((C.Window, C.Button, C.AlternateBase, C.ToolTipBase), "#262421"), ((C.Base,), "#171614"), ((C.WindowText, C.Text, C.ButtonText, C.ToolTipText, C.BrightText), "#F3EEE3"),
                     ((C.Highlight, C.Accent, C.Link), "#F97316"), ((C.HighlightedText,), "#171512"), ((C.PlaceholderText,), "#8A8378"), ((C.Light, C.Midlight), "#3A3732"), ((C.Dark, C.Mid), "#141311")):
        for r in roles: p.setColor(r, QColor(c))
    for r in (C.WindowText, C.Text, C.ButtonText): p.setColor(G.Disabled, r, QColor("#76706A"))
    app.setPalette(p)
    app.setStyleSheet("QToolTip{background:#262421;color:#F3EEE3;border:1px solid #4A453E;padding:3px} QMenuBar{background:#1B1A18} QMenuBar::item{padding:5px 9px;background:transparent} QMenuBar::item:selected{background:#35322E;border-radius:4px}")


class AltGr(QObject):
    """Windows confond AltGr et Ctrl+Alt : dans un texte, @ ou } s'écrivent au lieu de lancer un raccourci."""
    BOTH = Qt.KeyboardModifier.ControlModifier | Qt.KeyboardModifier.AltModifier
    def eventFilter(self, o, e):
        if e.type() == QEvent.Type.ShortcutOverride and e.modifiers() & self.BOTH == self.BOTH and e.text().isprintable() and e.text() and isinstance(o, (QLineEdit, QTextEdit, QPlainTextEdit)): e.accept(); return True
        return False


class Ramure:
    def __init__(self, qt):
        self.qt, self.windows, self.shelf, self.server = qt, [], None, None
        if WINDOWS: self.altgr = AltGr(qt); qt.installEventFilter(self.altgr)
        self.flash = flash.Flash(self._editors, lambda m: self.add(m, changed=True), self._flashed)
        qt.applicationStateChanged.connect(lambda s: vault.reload() if s == Qt.ApplicationState.ApplicationActive else None)

    # fenêtres

    def add(self, m, path=None, changed=False):
        w = Window(self, m, path, changed)
        self.windows.insert(0, w)
        if len(self.windows) > 1: w.move(self.windows[1].pos().x() + 28, self.windows[1].pos().y() + 28)
        w.show()
        w.raise_()
        w.activateWindow()
        if changed: w.saver.start()
        return w
    def front(self, w):
        if w in self.windows: self.windows.remove(w); self.windows.insert(0, w)
    def forget(self, w):
        if w in self.windows: self.windows.remove(w)
        if not self.windows and self.shelf: self.shelf.close()
    def _editors(self): return [(w.editor, w.name) for w in self.windows]
    def new(self): self.add(MindMap(Idea("Idée centrale")))
    def show_tour(self): self.add(tour())
    def show_models(self):
        self.shelf = self.shelf or Shelf(self.add)
        self.shelf.show_up()
    def quit_all(self):
        for w in list(self.windows):
            if not w.close(): return
        self.qt.quit()

    def ask_open(self, w):
        l = QFileDialog.getOpenFileNames(w, "Ouvrir une carte", prefs.get("dossier") or os.path.expanduser("~"), OPEN)[0]
        for p in l: prefs.set("dossier", os.path.dirname(p)); self.open(p)
    def open(self, path):
        """Les formats des autres s'ouvrent toujours dans une nouvelle carte : l'original n'est jamais réécrit."""
        path = os.path.realpath(path)
        old = next((w for w in self.windows if w.path == path), None)
        if old: old.show(); old.raise_(); old.activateWindow(); return old
        # Une carte vierge, jamais touchée, laisse la place.
        blank = next((w for w in self.windows if not w.path and not w.editor.modified and w.editor.map.root.text == "Idée centrale" and not w.editor.map.root.children), None)
        base, ext = os.path.splitext(os.path.basename(path))
        lost = {}
        try:
            data = Path(path).read_bytes()
            if ext[1:].lower() in formats.FOREIGN:
                m, lost = formats.read(data, ext[1:], base, os.path.dirname(path))
                w = self.add(m, changed=True)
            else: w = self.add(MindMap.load(data), path)
        except (OSError, Failure) as e:
            why = e.strerror if isinstance(e, OSError) else str(e)
            dialogs.tell(self.windows[0] if self.windows else None, f"« {os.path.basename(path)} » ne s'ouvre pas", why)
            return None
        self.note_recent(path)
        if blank: blank.close()
        if lost: dialogs.tell(w, "Carte importée, mais tout n'a pas suivi", "Ramure ne sait pas reprendre :\n" + "\n".join(f"• {k} : {v}" for k, v in sorted(lost.items())) + "\n\nLe fichier d'origine n'est pas modifié.")
        return w

    # fichiers récents

    def _recents(self):
        try: return [p for p in json.loads(prefs.get("recents") or "[]") if isinstance(p, str)]
        except ValueError: return []
    def note_recent(self, path): prefs.set("recents", json.dumps([path] + [p for p in self._recents() if p != path][:11], ensure_ascii=False))
    def fill_recent(self, menu):
        menu.clear()
        l = [p for p in self._recents() if os.path.exists(p)]
        for p in l: menu.addAction(os.path.basename(p).replace("&", "&&"), lambda p=p: self.open(p)).setToolTip(p)
        if l: menu.addSeparator(); menu.addAction("Effacer la liste", lambda: prefs.set("recents", "[]"))
        else: menu.addAction("Aucun").setEnabled(False)

    # brouillons : ce qui n'a pas encore de fichier survit à un arrêt brutal

    def new_draft(self): return new_id() + ".ramure"
    def keep_draft(self, name, m):
        try: state_dir().mkdir(parents=True, exist_ok=True); write_file(state_dir() / name, m.dump())
        except (OSError, Failure): pass
    def drop_draft(self, name): (state_dir() / name).unlink(missing_ok=True)
    def recover(self):
        """Une seule instance tourne : tout brouillon trouvé au départ est orphelin."""
        n = 0
        for f in sorted(state_dir().glob("*.ramure")) if state_dir().is_dir() else ():
            try: m = MindMap.load(f.read_bytes())
            except (OSError, Failure): continue
            w = self.add(m, changed=True)
            self.keep_draft(w.draft, m)
            f.unlink(missing_ok=True)
            w.canvas.say("Brouillon repris : cette carte n'avait pas été enregistrée")
            n += 1
        return n

    # saisie éclair

    def flash_toggle(self): self.flash.toggle()
    def _flashed(self):
        # Appelée sans aucune carte ouverte, elle ne laisse rien tourner derrière elle.
        if not self.windows: QTimer.singleShot(0, lambda: None if self.windows else self.qt.quit())
    def set_hotkey(self, w):
        now = flash.hotkey()
        if now is None:
            dialogs.tell(w, "Le raccourci se règle dans ton bureau", "Dans les réglages du clavier, ajoute un raccourci personnalisé qui lance :\n\nramure --eclair")
            return
        name = next((n for n, b in flash.COMBOS if b == now), now)
        l = ["Fermer"] + (["Retirer"] if now else []) + [n for n, b in flash.COMBOS if b != now]
        how = "Il marche depuis n'importe quelle app, même si Ramure est fermée : un petit guetteur démarre avec ta session Windows. « Retirer » l'enlève." if WINDOWS else "Il s'ajoute aux raccourcis personnalisés de GNOME et marche depuis n'importe quelle app, même si Ramure est fermée."
        k = dialogs.choose(w, "Raccourci de la saisie éclair", (f"Raccourci actuel : {name}." if now else "Aucun raccourci pour l'instant.") + "\n" + how, l)
        if not k: return
        ok = flash.set_hotkey(dict(flash.COMBOS).get(l[k], ""), " ".join(f'"{x}"' if "/" in x else x for x in command()) + " --eclair")
        if ok: return
        if WINDOWS: dialogs.tell(w, "Ce raccourci est déjà pris", "Une autre app utilise ces touches. Choisis-en un autre, ou libère-les dans cette app.")
        else: dialogs.tell(w, "GNOME a refusé ce raccourci", "Ajoute-le à la main dans Paramètres → Clavier, avec la commande : ramure --eclair")

    def show_guide(self):
        g = shared("guide/guide.html")
        if g: QDesktopServices.openUrl(QUrl.fromLocalFile(str(g)))
        else: QDesktopServices.openUrl(QUrl("https://github.com/obareau/ramure/blob/main/docs/GUIDE.md"))
    def about(self, w): QMessageBox.about(w, "Ramure", f"<b>Ramure {VERSION}</b> pour {NAME}<br>Une idée en appelle une autre.<br><br>Olivier Bareau, licence MIT.<br><a href='https://github.com/obareau/ramure'>github.com/obareau/ramure</a>")

    # une seule instance

    def serve(self):
        path = socket_path()
        QLocalServer.removeServer(path)
        s = self.server = QLocalServer(self.qt)
        s.setSocketOptions(QLocalServer.SocketOption.UserAccessOption)
        def visit():
            c = s.nextPendingConnection()
            def read():
                if not c.canReadLine(): return
                try: self.obey(json.loads(bytes(c.readLine())))
                except (ValueError, KeyError, TypeError): pass
                c.disconnectFromServer()
            c.readyRead.connect(read)
            c.disconnected.connect(c.deleteLater)
            read()
        s.newConnection.connect(visit)
        s.listen(path)
    def obey(self, d):
        # Le jeton du bureau autorise la fenêtre à passer devant.
        if d.get("token"): os.environ["XDG_ACTIVATION_TOKEN"] = str(d["token"])
        if d.get("eclair"): self.flash_toggle(); return
        for f in d.get("files", []): self.open(str(f))
        if not d.get("files"): self.new() if d.get("new") or not self.windows else (self.windows[0].show(), self.windows[0].raise_(), self.windows[0].activateWindow())


def ask_running(order):
    """Passe la demande à l'instance déjà ouverte. Faux s'il n'y en a pas."""
    s = QLocalSocket()
    s.connectToServer(socket_path())
    if not s.waitForConnected(500): return False
    let_front()
    s.write(json.dumps(order).encode() + b"\n")
    s.waitForBytesWritten(1000)
    if s.state() == QLocalSocket.LocalSocketState.ConnectedState: s.waitForDisconnected(1500)
    return True


def main(args):
    prepare()
    QApplication.setApplicationName("Ramure")
    QApplication.setOrganizationName("Ramure")
    QApplication.setApplicationVersion(VERSION)
    QApplication.setDesktopFileName(APP)
    qt = QApplication(sys.argv[:1])
    files = [os.path.abspath(QUrl(a).toLocalFile() if a.startswith("file:") else a) for a in args if not a.startswith("--")]
    order = {"files": files, "eclair": "--eclair" in args, "new": "--neuve" in args, "token": os.environ.get("XDG_ACTIVATION_TOKEN", "")}
    if ask_running(order): return 0
    dress(qt)
    fonts(qt)
    t = QTranslator(qt)
    if t.load("qtbase_fr", QLibraryInfo.path(QLibraryInfo.LibraryPath.TranslationsPath)): qt.installTranslator(t)
    icon = shared("ramure.png")
    qt.setWindowIcon(QIcon.fromTheme(APP, QIcon(str(icon)) if icon else QIcon()))
    app = Ramure(qt)
    app.serve()
    if WINDOWS: flash.ensure()
    vault.reload()
    n = app.recover()
    if order["eclair"]: app.flash.open()
    else:
        for f in files: app.open(f)
        if not app.windows and not n:
            if prefs.on("decouverte"): app.new()
            else: prefs.set("decouverte", True); app.show_tour()
    # Ctrl+C dans un terminal ferme l'app comme il faut.
    import signal
    signal.signal(signal.SIGINT, lambda *_: app.quit_all())
    beat = QTimer(qt, interval=500)
    beat.timeout.connect(lambda: None)
    beat.start()
    return qt.exec()
