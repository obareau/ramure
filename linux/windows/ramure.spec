# Lancé par fabrique.py. Deux programmes, un seul dossier : l'app, et la même avec une console pour --export et --selftest.
from pathlib import Path

ROOT = Path(SPECPATH).parent
DATA = [(ROOT / "build/guide", "guide"), (ROOT / "data/fonts", "fonts"), (ROOT / "build/ffmpeg", "ffmpeg"), (ROOT / "build/ramure.png", ".")]
a = Analysis([str(ROOT / "windows/lance.py")], pathex=[str(ROOT)], datas=[(str(s), str(Path("ramure/data") / d)) for s, d in DATA],
             hiddenimports=["PyQt6.QtMultimedia", "PyQt6.QtTest"], excludes=["tkinter", "PIL", "fontTools", "numpy"])
pyz = PYZ(a.pure)
def exe(name, console): return EXE(pyz, a.scripts, exclude_binaries=True, name=name, console=console, icon=str(ROOT / "build/ramure.png"), upx=False)
COLLECT(exe("Ramure", False), exe("ramure-console", True), a.binaries, a.datas, name="Ramure", upx=False)
