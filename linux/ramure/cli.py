"""Les commandes sans fenêtre."""
import os
import sys
from pathlib import Path

os.environ["QT_QPA_PLATFORM"] = "offscreen"
from PyQt6.QtWidgets import QApplication  # noqa: E402

from . import export, formats  # noqa: E402
from .canon import Library  # noqa: E402
from .model import Failure, MindMap, flat  # noqa: E402
from .prefs import prefs  # noqa: E402
from .system import fonts  # noqa: E402


def read(path):
    p = Path(path)
    ext = p.suffix[1:].lower()
    return formats.read(p.read_bytes(), ext, p.stem, str(p.parent)) if ext in formats.FOREIGN else (MindMap.load(p.read_bytes()), {})

def run(a):
    qt = QApplication(sys.argv[:1])  # noqa: F841 — les polices et les images en ont besoin
    fonts(qt, menus=False)
    prefs.volatile()
    if a[0] == "--selftest":
        from .selftest import run as go
        return go(qt)
    try:
        if a[0] == "--export":
            m, lost = read(a[1])
            for k, n in sorted(lost.items()): print(f"non repris : {k} ({n})", file=sys.stderr)
            # Comme dans la fenêtre : sans --mj, les secrets restent à la maison.
            if m.secrets and "--mj" not in a: m = m.for_players(); print("Version joueurs : sans les idées voilées, les notes ni les sons (--mj pour tout garder).", file=sys.stderr)
            export.write(m, Path(a[2]).suffix[1:].lower(), "--nuit" in a, a[2])
            return 0
        lib = Library.scan(a[1])
        if lib is None: raise Failure(f"« {a[1]} » n'est pas un dossier lisible")
        n = off = 0
        for i in read(a[2])[0].root.all():
            s = lib.state(i)
            if not s: continue
            n += 1
            if s.off: off += 1; print(f"≠ {flat(i.text)} : " + {"changed": "la fiche a changé", "missing": "fiche introuvable", "clash": " ; ".join(s.what or [])}[s.kind])
        print(f"{n} liées, {off} divergentes")
        return 1 if off else 0
    except (OSError, Failure) as e: print(e, file=sys.stderr); return 1
