#!/usr/bin/env python3
"""Fabrique build/Ramure-<version>-installateur.exe et build/Ramure-<version>-windows.zip. Demande Inno Setup 6, PyQt6, pyinstaller et pillow, et dans build/ffmpeg :
ffmpeg.exe, ffprobe.exe et leurs DLL (paquet « lgpl-shared » de github.com/BtbN/FFmpeg-Builds)."""
import _winapi
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
from importlib import metadata
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT, BUILD = HERE.parent, HERE.parent / "build"
version = re.search(r'VERSION = "(.+?)"', (ROOT / "ramure/__init__.py").read_text("utf-8"))[1]
for f in "ffmpeg.exe", "ffprobe.exe":
    if not (BUILD / "ffmpeg" / f).exists(): sys.exit(f"il manque build/ffmpeg/{f}")
places = [Path(os.environ[v]) / s / "Inno Setup 6/ISCC.exe" for v, s in (("LOCALAPPDATA", "Programs"), ("ProgramFiles(x86)", ""), ("ProgramFiles", "")) if v in os.environ]
inno = shutil.which("ISCC") or next((p for p in places if p.exists()), None)
if not inno: sys.exit("il manque Inno Setup 6 : winget install JRSoftware.InnoSetup")

def run(*a): subprocess.run([sys.executable, *map(str, a)], check=True, cwd=ROOT)

run("guide.py", BUILD / "guide", "--windows")
shutil.copy(ROOT.parent / "docs/icone.png", BUILD / "ramure.png")
Image.open(BUILD / "ramure.png").save(BUILD / "ramure.ico", sizes=[(n, n) for n in (16, 24, 32, 48, 64, 128, 256)])
run("-m", "PyInstaller", "--noconfirm", "--clean", "--log-level", "WARN", "--distpath", BUILD / "dist", "--workpath", BUILD / "travail", HERE / "ramure.spec")
out = BUILD / "dist/Ramure"
shutil.copy(ROOT.parent / "LICENSE", out / "LICENSE.txt")

# Ce qui est livré avec Ramure garde sa licence et dit où sont ses sources.
lic = out / "Licences"
lic.mkdir()
ff = subprocess.run([str(BUILD / "ffmpeg/ffmpeg.exe"), "-version"], capture_output=True, text=True, check=True).stdout.split()[2]
def packed(name, to):
    d = metadata.distribution(name)
    shutil.copy(next(d.locate_file(f) for f in d.files if f.name == "LICENSE"), lic / to)
    return d.version
qt, pyqt = packed("PyQt6-Qt6", "Qt.txt"), packed("PyQt6", "PyQt6.txt")
packed("PyQt6-sip", "PyQt6-sip.txt")
shutil.copy(next((BUILD / "ffmpeg").glob("LICENSE*")), lic / "FFmpeg.txt")
for f in (ROOT / "data/fonts/licences").glob("*.txt"): shutil.copy(f, lic / f"Police {f.name}")
py = Path(sys.base_prefix) / "LICENSE.txt"
if py.exists(): shutil.copy(py, lic / "Python.txt")
(lic / "LISEZ-MOI.txt").write_text(f"""Le code de Ramure est sous licence MIT : LICENSE.txt.
https://github.com/obareau/ramure/tree/v{version}-windows

Ce programme contient aussi PyQt6, sous GPL 3. Pris en entier, il se redistribue donc aux conditions de la GPL 3.

PyQt6 {pyqt}, GPL 3 : https://pypi.org/project/PyQt6/{pyqt}/#files
Qt {qt}, LGPL 3 : https://download.qt.io/official_releases/qt/
FFmpeg {ff}, LGPL : https://ffmpeg.org et https://github.com/BtbN/FFmpeg-Builds
Python {sys.version.split()[0]}, licence PSF : https://www.python.org/downloads/source/
DejaVu Sans Mono : https://dejavu-fonts.github.io
Ubuntu Sans Ramure, tirée d'Ubuntu Sans par windows/polices.py : https://github.com/canonical/Ubuntu-Sans-fonts
""", "utf-8-sig")
# Inno Setup s'arrête à 260 caractères par chemin : il passe par une jonction courte, où que soit le dépôt.
with tempfile.TemporaryDirectory(prefix="r") as t:
    short = Path(t) / "r"
    _winapi.CreateJunction(str(ROOT.parent), str(short))
    try: subprocess.run([str(inno), "/Q", f"/DVersion={version}", str(short / ROOT.name / "windows/ramure.iss")], check=True)
    finally: short.rmdir()
print(BUILD / f"Ramure-{version}-installateur.exe")
print(shutil.make_archive(str(BUILD / f"Ramure-{version}-windows"), "zip", out.parent, "Ramure"))
sums = "".join(f"{hashlib.sha256(f.read_bytes()).hexdigest()}  {f.name}\n" for f in (BUILD / f"Ramure-{version}-installateur.exe", BUILD / f"Ramure-{version}-windows.zip"))
(BUILD / "SHA256SUMS").write_text(sums, "utf-8", newline="\n")
