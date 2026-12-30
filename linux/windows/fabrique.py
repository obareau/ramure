#!/usr/bin/env python3
"""Fabrique build/Ramure-<version>-windows.zip. Demande PyQt6, pyinstaller et pillow, et dans build/ffmpeg :
ffmpeg.exe, ffprobe.exe et leurs DLL (paquet « lgpl-shared » de github.com/BtbN/FFmpeg-Builds)."""
import re
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT, BUILD = HERE.parent, HERE.parent / "build"
version = re.search(r'VERSION = "(.+?)"', (ROOT / "ramure/__init__.py").read_text("utf-8"))[1]
for f in "ffmpeg.exe", "ffprobe.exe":
    if not (BUILD / "ffmpeg" / f).exists(): sys.exit(f"il manque build/ffmpeg/{f}")

def run(*a): subprocess.run([sys.executable, *map(str, a)], check=True, cwd=ROOT)

run("guide.py", BUILD / "guide", "--windows")
shutil.copy(ROOT.parent / "docs/icone.png", BUILD / "ramure.png")
run("-m", "PyInstaller", "--noconfirm", "--clean", "--log-level", "WARN", "--distpath", BUILD / "dist", "--workpath", BUILD / "travail", HERE / "ramure.spec")
out = BUILD / "dist/Ramure"
shutil.copy(ROOT.parent / "LICENSE", out / "LICENSE.txt")
print(shutil.make_archive(str(BUILD / f"Ramure-{version}-windows"), "zip", out.parent, "Ramure"))
