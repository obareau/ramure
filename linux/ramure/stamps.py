"""Les tampons. Leur nom de fichier est celui de Freeplane, pour l'aller-retour ; le dessin est le nôtre."""
from collections import namedtuple
from functools import lru_cache

from PyQt6.QtCore import QByteArray, QPointF as P, QRectF as R
from PyQt6.QtGui import QPainterPath, QPen, QTransform
from PyQt6.QtSvg import QSvgRenderer

from .theme import ACCENT, css, inset, mono, poly, rounded

Stamp = namedtuple("Stamp", "name symbol label color")
Y, B, D, G, O, K = "#E9B93A", "#3B6EA8", "#D64533", "#5E8C4A", "#F97316", "#D4759B"

# Dessinés dans un carré de 24. « * » : tracé au lieu d'aplat. « signe:x » : le signe est ajouré dans la forme.
ART = {
    "bulb": '<path d="M12 1.5a7.5 7.5 0 0 0-4.3 13.6c.8.6 1.3 1.3 1.3 2.2h6c0-.9.5-1.6 1.3-2.2A7.5 7.5 0 0 0 12 1.5z"/><rect x="9" y="18.6" width="6" height="1.8" rx=".9"/><rect x="10" y="21.2" width="4" height="1.8" rx=".9"/>',
    "star": '<path d="M12 1.5l3.2 6.9 7.5.9-5.5 5.2 1.4 7.4L12 18.2l-6.6 3.7 1.4-7.4L1.3 9.3l7.5-.9z"/>',
    "flag": '<rect x="3.5" y="1.5" width="2.4" height="21" rx="1.2"/><path d="M7 3.5c4.5-2.4 8 2.2 14 0v10.5c-6 2.2-9.5-2.4-14 0z"/>',
    "clock": '<path fill-rule="evenodd" d="M12 1.5a10.5 10.5 0 1 0 0 21 10.5 10.5 0 0 0 0-21zM10.9 5.5h2.2v5.9l4 2.4-1.1 1.9-5.1-3.1z"/>',
    "calendar": '<path fill-rule="evenodd" d="M4 4h16a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2zm0 6v10h16V10z"/><rect x="6" y="1.5" width="2.4" height="4.5" rx="1"/><rect x="15.6" y="1.5" width="2.4" height="4.5" rx="1"/><path d="M6 12h3v2.5H6zM10.5 12h3v2.5h-3zM15 12h3v2.5h-3zM6 16h3v2.5H6zM10.5 16h3v2.5h-3z"/>',
    "bell": '<path d="M12 1.5a1.6 1.6 0 0 0-1.6 1.7C7.300 4 5.200 6.700 5.200 10v5L3 18.200v.8h18v-.8L18.800 15v-5c0-3.300-2.100-6-5.200-6.800A1.600 1.600 0 0 0 12 1.500z"/><path d="M9.300 20.200h5.400a2.700 2.500 0 0 1-5.400 0z"/>',
    "mail": '<path d="M2 5.500h20l-10 7.800z"/><path d="M1.500 7.500L12 15.700 22.500 7.500V19H1.500z"/>',
    "phone": '<path d="M6.500 1.800L9.800 7 7.700 9.500c1.200 2.700 4.100 5.600 6.800 6.800l2.500-2.100 5.200 3.300-1.200 4C12 24 0 12 2.500 3z"/>',
    "person": '<circle cx="12" cy="7" r="5"/><path d="M2.500 22c0-5.500 4-8.500 9.500-8.500s9.500 3 9.500 8.500z"/>',
    "group": '<circle cx="12" cy="8" r="3.900"/><path d="M5 20.500c0-4.500 3-7 7-7s7 2.500 7 7z"/><circle cx="4.300" cy="8.800" r="2.700"/><circle cx="19.700" cy="8.800" r="2.700"/><path d="M0 18c0-3.500 1.800-5.500 4.500-5.500.9 0 1.500.2 2 .5C4.700 14.200 3.700 16 3.500 18zM24 18c0-3.500-1.800-5.500-4.500-5.500-.9 0-1.500.2-2 .5 1.800 1.200 2.800 3 3 5z"/>',
    "house": '<path d="M12 2L1 12h3v10h6v-6.500h4V22h6V12h3z"/>',
    "globe": '*<circle cx="12" cy="12" r="9.500"/><ellipse cx="12" cy="12" rx="4.300" ry="9.500"/><path d="M2.500 12h19M4 7h16M4 17h16"/>',
    "clip": '*<path d="M20 11l-8.500 8.500a5.300 5.300 0 0 1-7.500-7.500L13 3a3.600 3.600 0 0 1 5 5l-9 9a1.800 1.800 0 0 1-2.500-2.500L14.500 6.500"/>',
    "folder": '<path d="M1.500 5.500a2 2 0 0 1 2-2h5l2.500 3h9.500a2 2 0 0 1 2 2V19a2 2 0 0 1-2 2h-17a2 2 0 0 1-2-2z"/>',
    "pencil": '<path d="M16.500 2.500l5 5L8 21l-6.500 1.500L3 16zM15 6.500"/>',
    "loupe": '*<circle cx="10" cy="10" r="7"/><path d="M15.300 15.300L22 22"/>',
    "plane": '<path d="M22.500 1.500L1.500 10l6.500 3.200L19 5 10.500 15v7l3.700-4.500 4.300 2.200z"/>',
    "music": '<path d="M9 3.500L21 1v15.500a3.600 3.300 0 1 1-2.400-3.100V6.700L11.400 8.200v11.300A3.600 3.300 0 1 1 9 16.400z"/>',
    "smile": '*<circle cx="12" cy="12" r="9.500"/><path d="M7.300 14c1 2.200 2.700 3.200 4.700 3.200s3.700-1 4.700-3.200M8.700 8.500v1M15.300 8.500v1"/>',
    "flame": '<path d="M12.500 1c.6 4 5.500 6.500 6.800 11.500C20.800 18.500 17 23 12 23S3 19 4.300 13.500c.6-2.300 2-3.800 2.700-6 1.200.8 1.800 2 2 3.500C11.500 8.500 12.700 5 12.500 1z"/>',
    "dot": '<circle cx="12" cy="12" r="9.500"/>',
    "arrow": '*<path d="M3 12h17M13 5l7 7-7 7"/>',
    "list": '*<path d="M8.500 5h13M8.500 12h13M8.500 19h13M3 5h.500M3 12h.500M3 19h.500"/>',
    "wand": '*<path d="M3 21L14 10M17 3v5M14.500 5.500h5M20 12v4M18 14h4M9 3v3M7.500 4.500h3"/>',
    "lock": '<path fill-rule="evenodd" d="M6 10V7.500a6 6 0 0 1 12 0V10h1.500a1.500 1.500 0 0 1 1.500 1.500v9a1.500 1.500 0 0 1-1.500 1.500h-15A1.500 1.500 0 0 1 3 20.500v-9A1.500 1.500 0 0 1 4.500 10zm2.500 0h7V7.500a3.500 3.500 0 0 0-7 0z"/>',
    "screen": '<path fill-rule="evenodd" d="M3 3h18a1.500 1.500 0 0 1 1.500 1.500v12A1.500 1.500 0 0 1 21 18H3a1.500 1.500 0 0 1-1.500-1.500v-12A1.500 1.500 0 0 1 3 3zm.500 2v9h17V5z"/><path d="M9.500 18h5l1 4h-7z"/>',
    "thumb": '<path d="M2 3h4v11H2zM7.500 3.500h10c3 0 4 3.500 4.500 7 .3 2.500-.5 3.500-2.500 3.500h-5c.8 3 .8 8-2.500 8.500 0-4-2-6-4.500-8.500z"/>',
    "tag": '<path fill-rule="evenodd" d="M2 2h9.500L22.500 13 13 22.500 2 11.500zm4.500 2.500a2 2 0 1 0 0 4 2 2 0 0 0 0-4z"/>',
    "eye": '<path fill-rule="evenodd" d="M12 5C6.500 5 2.500 8.500.5 12c2 3.500 6 7 11.500 7s9.500-3.500 11.500-7C21.500 8.500 17.500 5 12 5zm0 2.800a4.200 4.200 0 1 1 0 8.400 4.200 4.200 0 0 1 0-8.400z"/><path d="M4 1.500L22 20.500 20 22.500 2 3.500z"/>',
    "turn": '*<path d="M4 4v5a5 5 0 0 0 5 5h11M15 9l5 5-5 5"/>',
    "plus": '*<path d="M12 4v16M4 12h16"/>',
    "link": '*<path d="M5 19L19 5M8 5h11v11"/>',
    "brace": '*<path d="M9 3C5 3 7 11 3 12c4 1 2 9 6 9M15 3c4 0 2 8 6 9-4 1-2 9-6 9"/>',
    "check": '*<path d="M4 13l5 7L20 4"/>',
    "fold": '*<path d="M12 1v6M9 4.500l3 3 3-3M12 23v-6M9 19.500l3-3 3 3M3 12h18"/>',
    "hand": '<path d="M9 11V3.500a1.700 1.700 0 0 1 3.400 0V9l6.600 1.500c1.500.4 2.300 1.500 2 3l-1 5.500c-.5 2.500-2 3.500-4.500 3.500h-3c-1.500 0-2.700-.6-3.600-1.800L4.500 15c-1-1.500 1-3 2.300-1.900z"/><path d="M5.500 9.500a6 6 0 0 1 1-7.500l1.300 1.500a4 4 0 0 0-.6 5zM14 6.500l1.900.500a6 6 0 0 0-1.200-4.900l-1.500 1.300c.7.9 1 2 .8 3.100z"/>',
    "sides": '*<path d="M2 12h20M7 7l-5 5 5 5M17 7l5 5-5 5"/>',
    "frame": '*<path d="M3 8V5a2 2 0 0 1 2-2h3M16 3h3a2 2 0 0 1 2 2v3M21 16v3a2 2 0 0 1-2 2h-3M8 21H5a2 2 0 0 1-2-2v-3"/>',
    "palette": '<path fill-rule="evenodd" d="M12 2C5.500 2 1 6.500 1 12s4.500 10 10 10c2.500 0 3-1.700 2.200-3.200-.9-1.700.2-3.300 2.300-3.300H19c2.500 0 4-1.500 4-4C23 6 18 2 12 2zM6 10.500a1.800 1.800 0 1 1 0 3.600 1.800 1.800 0 0 1 0-3.600zM8.500 5.500a1.800 1.800 0 1 1 0 3.600 1.800 1.800 0 0 1 0-3.600zM14.500 5a1.800 1.800 0 1 1 0 3.600 1.800 1.800 0 0 1 0-3.600zM19 9a1.700 1.700 0 1 1 0 3.400A1.700 1.700 0 0 1 19 9z"/>',
    "note": '*<path d="M4 4h16a1 1 0 0 1 1 1v14a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1zM3 6h18M7 11h10M7 15h7"/>',
    "moon": '<path d="M20.500 15.500A9.500 9.500 0 1 1 9.500 2.500a8 8 0 0 0 11 13z"/>',
    "die": '<path fill-rule="evenodd" d="M5 2h14a3 3 0 0 1 3 3v14a3 3 0 0 1-3 3H5a3 3 0 0 1-3-3V5a3 3 0 0 1 3-3zm2.500 3.500a2 2 0 1 0 0 4 2 2 0 0 0 0-4zM12 10a2 2 0 1 0 0 4 2 2 0 0 0 0-4zm4.500 4.500a2 2 0 1 0 0 4 2 2 0 0 0 0-4z"/>',
    "cable": '*<path d="M6 2v4M10 2v4M4 6h8v4a4 4 0 0 1-8 0zM8 14v3a4 4 0 0 0 8 0v-3M12 14h8v-3a4 4 0 0 0-8 0zM16 7V2"/>',
    "waves": '*<circle cx="12" cy="12" r="1.500"/><path d="M8 8a5.500 5.500 0 0 0 0 8M16 8a5.500 5.500 0 0 1 0 8M4.500 4.500a10.500 10.500 0 0 0 0 15M19.500 4.500a10.500 10.500 0 0 1 0 15"/>',
    "coin": '*<circle cx="12" cy="12" r="9.500"/><path d="M12 6.500v11M9.500 8.500L12 6.500"/>',
    "swords": '*<path d="M3 3l13 13M21 3L8 16M13.500 18.500l5-5M10.500 18.500l-5-5M17 17l4 4M7 17l-4 4"/>',
    "next": '<path d="M3 4l9 8-9 8zM12 4l9 8-9 8z"/>',
    "big": '*<path d="M14 3h7v7M21 3l-8 8M10 21H3v-7M3 21l8-8"/>',
    "curtain": '<path d="M1.500 2h21v3h-21zM3 6h7c0 7-2 12-7 14zM21 6h-7c0 7 2 12 7 14z"/>',
    "book": '*<path d="M4 3h13a2 2 0 0 1 2 2v16H6a2 2 0 0 1-2-2zM8 8h7M8 12h7"/>',
    "erase": '*<path d="M8 5h13v14H8l-6-7zM11 9l6 6M17 9l-6 6"/>',
}

ALL = [Stamp(f"full-{n}", f"disc:{n}", f"Priorité {n}", None) for n in range(1, 6)] + [Stamp(f"{n}%", "", f"Avancement {n} %", None) for n in (0, 25, 50, 75, 100)] + [Stamp(*s) for s in (
    ("idea", "bulb", "Idée", Y), ("help", "disc:?", "Question", B), ("messagebox_warning", "tri:!", "Attention", Y), ("button_cancel", "disc:×", "Refusé", D),
    ("info", "disc:i", "Information", B), ("bookmark", "star", "Excellent", Y), ("flag", "flag", "Drapeau rouge", D), ("flag-green", "flag", "Drapeau vert", G),
    ("flag-blue", "flag", "Drapeau bleu", B), ("clock", "clock", "Temps", None), ("calendar", "calendar", "Date", None), ("bell", "bell", "Rappel", None),
    ("kmail", "mail", "Courrier", None), ("kaddressbook", "phone", "Téléphone", None), ("male1", "person", "Personne", None), ("group", "group", "Groupe", None),
    ("gohome", "house", "Maison", None), ("internet", "globe", "Internet", None), ("attach", "clip", "Pièce jointe", None), ("folder", "folder", "Dossier", None),
    ("edit", "pencil", "À écrire", None), ("xmag", "loupe", "À chercher", None), ("launch", "plane", "Lancer", None), ("knotify", "music", "Musique", None),
    ("ksmiletris", "smile", "Content", None), ("clanbomber", "flame", "Explosif", D))]
MORE = [Stamp(f"full-{n}", f"disc:{n}", f"Priorité {n}", None) for n in (6, 7, 8, 9, 0)] + [Stamp(*s) for s in (
    ("flag-yellow", "flag", "Drapeau jaune", Y), ("flag-orange", "flag", "Drapeau orange", O), ("flag-pink", "flag", "Drapeau rose", K), ("flag-black", "flag", "Drapeau noir", None),
    ("go", "dot", "Feu vert", G), ("prepare", "dot", "Feu orange", Y), ("stop", "dot", "Feu rouge", D), ("stop-sign", "oct:×", "Stop", D), ("closed", "disc:−", "Fermé", D),
    ("back", "arrow180", "Retour", None), ("forward", "arrow0", "Avant", None), ("up", "arrow270", "Haut", None), ("down", "arrow90", "Bas", None), ("list", "list", "Liste", None),
    ("wizard", "wand", "Magie", None), ("password", "lock", "Secret", None), ("desktop_new", "screen", "Ordinateur", None), ("female1", "person", "Personne", None),
    ("smily_bad", "thumb", "Mécontent", None))]
KNOWN = {s.name: s for s in MORE + ALL}
def label(n): return KNOWN[n].label if n in KNOWN else n


@lru_cache(256)
def _svg(symbol, color):
    turn = "0"
    if symbol.startswith("arrow"): symbol, turn = "arrow", symbol[5:]
    a = ART[symbol]
    how = f'fill="none" stroke="{color}" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"' if a[0] == "*" else f'fill="{color}"'
    return QSvgRenderer(QByteArray(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><g transform="rotate({turn} 12 12)" {how}>{a.lstrip("*")}</g></svg>'.encode()))

@lru_cache(64)
def _cut(symbol):
    kind, sign = symbol.split(":")
    p, mid, size = QPainterPath(), P(12, 12), 17
    if kind == "disc": p.addEllipse(mid, 10.5, 10.5)
    elif kind == "tri": p, mid, size = poly((12, 1.5), (23.5, 22), (.5, 22)), P(12, 15), 15
    else: p = poly(*((12 + 11 * x, 12 + 11 * y) for x, y in ((-.42, -1), (.42, -1), (1, -.42), (1, .42), (.42, 1), (-.42, 1), (-1, .42), (-1, -.42))))
    t = QPainterPath()
    t.addText(P(0, 0), mono(size, True), sign)
    c = t.boundingRect().center()
    return p.subtracted(QTransform.fromTranslate(mid.x() - c.x(), mid.y() - c.y()).map(t))

def symbol(p, name, r, color):
    """Un dessin dans le carré `r`."""
    if ":" in name:
        k = r.width() / 24
        p.fillPath(QTransform(k, 0, 0, k, r.x(), r.y()).map(_cut(name)), color)
    else:
        o = p.opacity()
        p.setOpacity(o * color.alphaF())
        _svg(name, color.name()).render(p, r)
        p.setOpacity(o)

def draw(p, name, r, ink):
    c, q = r.center(), min(r.width(), r.height()) / 2 - 1.5
    if name.endswith("%") and name[:-1].isdecimal():
        v = int(name[:-1])
        p.setBrush(ACCENT)
        p.setPen(QPen(ACCENT, 0))
        if v >= 100: p.drawEllipse(c, q - 2, q - 2)
        elif v > 0: p.drawPie(R(c.x() - q + 2, c.y() - q + 2, q * 2 - 4, q * 2 - 4), 90 * 16, -int(v * 57.6))
        p.setBrush(ink.__class__(0, 0, 0, 0))
        p.setPen(QPen(ink, 1.4))
        p.drawEllipse(c, q, q)
        return
    s = KNOWN.get(name)
    k = min(r.width(), r.height()) * 0.92
    symbol(p, s.symbol if s else "tag", R(c.x() - k / 2, c.y() - k / 2, k, k), css(s.color) if s and s.color else ink)

def eye(p, r, ground):
    """L'œil barré posé sur le bord d'une idée voilée."""
    p.fillPath(rounded(inset(r, -3, -1), 4), ground)
    symbol(p, "eye", R(r.center().x() - 7.5, r.center().y() - 7.5, 15, 15), ACCENT)
