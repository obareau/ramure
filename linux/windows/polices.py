#!/usr/bin/env python3
"""Tire de la police variable « Ubuntu Sans » les deux graisses des menus. Usage : polices.py UbuntuSans[wdth,wght].ttf dossier

Qt sous Windows n'affiche que la graisse la plus fine d'une police variable. La licence d'Ubuntu demande
qu'une version modifiée garde le nom d'origine et y ajoute de quoi la distinguer. Demande fonttools."""
import sys
from pathlib import Path

from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

FAMILY = "Ubuntu Sans Ramure"
for style, weight in ("Regular", 400), ("Bold", 700):
    f = instantiateVariableFont(TTFont(sys.argv[1]), {"wght": weight, "wdth": 100})
    n, bold = f["name"], style == "Bold"
    for i in (16, 17, 21, 22, 25): n.removeNames(nameID=i)
    for i, v in ((1, FAMILY), (2, style), (3, f"{FAMILY} {style}"), (4, f"{FAMILY} {style}"), (6, f"{FAMILY.replace(' ', '')}-{style}")): n.setName(v, i, 3, 1, 0x409)
    f["OS/2"].usWeightClass = weight
    f["OS/2"].fsSelection = f["OS/2"].fsSelection & ~0x61 | (0x20 if bold else 0x40)
    f["head"].macStyle = 1 if bold else 0
    f.save(Path(sys.argv[2]) / f"UbuntuSansRamure-{style}.ttf")
