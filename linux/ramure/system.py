"""Ce qui change d'un système à l'autre. Tout le reste de l'app est commun à Linux et à Windows."""
import os
import re
import subprocess
import sys
from pathlib import Path
from urllib.parse import quote, unquote, urlparse

WINDOWS = sys.platform == "win32"
NAME = "Windows" if WINDOWS else "Linux"
APP = "io.github.obareau.ramure"
HERE = Path(__file__).resolve().parent
# Sans quoi chaque appel à ffmpeg ferait clignoter une console.
QUIET = {"creationflags": subprocess.CREATE_NO_WINDOW} if WINDOWS else {}


def shared(name):
    """Un fichier livré avec l'app : guide, icône, polices."""
    return next((p for p in (HERE / "data" / name, HERE.parent / "build" / name, HERE.parent / "data" / name) if p.exists()), None)

def tool(name):
    """ffmpeg et ffprobe : ceux livrés avec l'app s'il y en a, sinon ceux du système."""
    p = shared(f"ffmpeg/{name}.exe") if WINDOWS else None
    return str(p) if p else name

def socket_path():
    if WINDOWS:
        import getpass
        return f"ramure-{getpass.getuser()}"
    return os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", f"ramure-{os.getuid()}.sock")

def state_dir():
    home = os.environ.get("XDG_STATE_HOME") or (os.environ.get("LOCALAPPDATA") if WINDOWS else None) or Path.home() / ".local/state"
    return Path(home) / "Ramure" / "brouillons"

def command():
    """De quoi relancer cette app : une fois installée, sinon le lanceur du dépôt."""
    import shutil
    if getattr(sys, "frozen", False): return [str(Path(sys.executable).with_name("Ramure.exe"))]
    here = HERE.parent / "bin" / "ramure"
    if WINDOWS:
        w = Path(sys.executable).with_name("pythonw.exe")
        return [str(w if w.exists() else sys.executable), "-I", str(here)]
    return [str(here)] if here.exists() else ["ramure"] if shutil.which("ramure") else [sys.executable, "-m", "ramure"]


# fichiers

def to_uri(path):
    if WINDOWS: path = path.replace("\\", "/"); path = "/" + path if path[1:2] == ":" else path
    return "file://" + quote(path, safe="/:" if WINDOWS else "/")
def from_uri(uri):
    p = unquote(urlparse(uri).path)
    return p[1:] if WINDOWS and re.match(r"/[A-Za-z]:", p) else p
def remote(path):
    """Un dossier du réseau : un fichier importé n'a pas à y faire connecter Windows tout seul."""
    return WINDOWS and path.replace("\\", "/").startswith("//")

RESERVED = re.compile(r"(con|prn|aux|nul|com\d|lpt\d)(\..*)?$", re.I)
def file_name(s):
    """Retire ce que Windows refuse dans un nom de fichier."""
    if not WINDOWS: return s
    s = re.sub(r'[<>"\\|?*\x00-\x1f]', "-", s).rstrip(". ")
    return "_" + s if RESERVED.match(s) else s

def show_file(path):
    """Montre le fichier dans son dossier, sans jamais le lancer."""
    if WINDOWS: subprocess.Popen(f'explorer.exe /select,"{os.path.normpath(path)}"'); return
    from PyQt6.QtCore import QUrl
    from PyQt6.QtDBus import QDBusConnection, QDBusMessage
    from PyQt6.QtGui import QDesktopServices
    m = QDBusMessage.createMethodCall("org.freedesktop.FileManager1", "/org/freedesktop/FileManager1", "org.freedesktop.FileManager1", "ShowItems")
    m.setArguments([[QUrl.fromLocalFile(path).toString(QUrl.ComponentFormattingOption.FullyEncoded)], ""])
    if QDBusConnection.sessionBus().call(m, timeout=3000).type() == QDBusMessage.MessageType.ErrorMessage: QDesktopServices.openUrl(QUrl.fromLocalFile(os.path.dirname(path)))


# démarrage

def prepare():
    """Avant QApplication. FreeType dessine les lettres comme sous Ubuntu : mêmes largeurs, mêmes coupures de ligne."""
    if not WINDOWS: return
    os.environ.setdefault("QT_QPA_PLATFORM", "windows:fontengine=freetype")
    import ctypes
    # L'installateur reconnaît ainsi que Ramure est ouverte. La marque disparaît avec elle.
    ctypes.windll.kernel32.CreateMutexW(None, False, "Ramure-ouverte")
    ctypes.windll.shell32.SetCurrentProcessExplicitAppUserModelID(APP)

def fonts(qt, menus=True):
    """Windows n'a pas les polices d'Ubuntu : elles viennent avec l'app."""
    d = shared("fonts") if WINDOWS else None
    if not d: return
    from PyQt6.QtGui import QFont, QFontDatabase
    for f in sorted(d.glob("*.ttf")): QFontDatabase.addApplicationFont(str(f))
    if menus: qt.setFont(QFont("Ubuntu Sans Ramure", 11))

def let_front():
    """L'app déjà ouverte a le droit de passer devant."""
    if WINDOWS:
        import ctypes
        ctypes.windll.user32.AllowSetForegroundWindow(ctypes.c_uint32(0xFFFFFFFF))
