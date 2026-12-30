#!/usr/bin/env python3
"""Le guide du Mac, avec les touches et les menus d'Ubuntu ou de Windows. Usage : guide.py dossier_de_sortie [--windows]

Réécrit aussi docs/GUIDE-ubuntu.md ou docs/GUIDE-windows.md, celui qu'on lit sur GitHub."""
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WINDOWS = "--windows" in sys.argv
KEYS = [("⌃", "Ctrl"), ("⌘", "Ctrl"), ("⌥", "Alt"), ("⇧", "Maj")]
# Ce qui se passe autrement ici. Un passage introuvable arrête la fabrication : le guide du Mac a changé.
SWAPS = [
    ("(⌘?)", "(F1)"),
    ("**⌃⌥I**, depuis n'importe quelle app. Un petit boîtier s'ouvre par-dessus.", "Ton raccourci, depuis n'importe quelle app. Un petit boîtier s'ouvre par-dessus. La première fois, choisis-le : menu Fichier → **Raccourci de la saisie éclair…**"),
    ("Ramure doit être ouverte, même sans fenêtre. Si ⌃⌥I gêne une autre app : menu Ramure → **Raccourci de la saisie éclair**.",
     "Le raccourci marche même si Ramure est fermée : un petit guetteur démarre avec ta session Windows. « Retirer », au même endroit, l'enlève." if WINDOWS else
     "Le raccourci est rangé parmi ceux de GNOME et marche même si Ramure est fermée. Sur un autre bureau, crée toi-même un raccourci qui lance `ramure --eclair`."),
    ("| ⌃⌥I, depuis toute app |", "| ton raccourci, depuis toute app |"),
    ("tant que Ramure tourne", "tant que Ramure reste ouverte"),
    ("sauf si tu décoches « Version joueurs »", "sauf si tu choisis « Tout exporter »"),
    ("| ⌘[, ⌘], ⌘0 |", "| Alt+←, Alt+→, ⌘0 |"),
    ("⌘S enregistre, ⌘Z annule tout", "⌘S enregistre la première fois, ensuite tout s'enregistre seul ; ⌘Z annule tout"),
]


def touches(s):
    def keys(m): return "+".join(dict.fromkeys(n for k, n in KEYS if k in m[1])) + (" " if m[2] == " " else "" if not m[2] else "+" + m[2])
    return re.sub(r"([⌃⌥⇧⌘]+)([^\s|*,)]?| )", keys, s)

def adapt(s):
    for a, b in SWAPS:
        if a not in s: sys.exit(f"passage absent du guide : {a}")
        s = s.replace(a, b)
    return touches(s)


out = Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory() as t:
    shutil.copytree(ROOT / "docs", t, dirs_exist_ok=True)
    g = Path(t) / "GUIDE.md"
    text = adapt(g.read_text("utf-8"))
    g.write_text(text, "utf-8")
    (ROOT / f"docs/GUIDE-{'windows' if WINDOWS else 'ubuntu'}.md").write_text(text, "utf-8", newline="\n")
    subprocess.run([sys.executable, ROOT / "scripts/make_guide.py", g, out], check=True)
page = out / "guide.html"
page.write_text(page.read_text("utf-8").replace("Menlo,monospace", "'DejaVu Sans Mono',monospace"), "utf-8")
