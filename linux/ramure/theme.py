"""Couleurs, papier et lettres."""
from dataclasses import dataclass
from functools import lru_cache

from PyQt6.QtCore import QPointF as P, QRectF as R, Qt
from PyQt6.QtGui import QColor, QFont, QFontMetricsF, QPainterPath, QTextLayout, QTextOption


def rgb(v, a=1.0):
    c = QColor((v >> 16) & 255, (v >> 8) & 255, v & 255)
    c.setAlphaF(a)
    return c

def css(s):
    """« #RRGGBB » ou « #RRGGBBAA » (transparence ignorée)."""
    h = (s or "").removeprefix("#")
    try: return rgb(int(h[:6], 16)) if len(h) in (6, 8) else None
    except ValueError: return None

def alpha(c, a):
    c = QColor(c)
    c.setAlphaF(a)
    return c

def luminance(c):
    def l(x): return x / 12.92 if x <= 0.03928 else ((x + 0.055) / 1.055) ** 2.4
    return 0.2126 * l(c.redF()) + 0.7152 * l(c.greenF()) + 0.0722 * l(c.blueF())
def contrast(a, b):
    a, b = luminance(a), luminance(b)
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)

BG, PANEL, LINE, CREAM, ACCENT, DARK, SHINE = map(rgb, (0x0A0A0A, 0x1B1A18, 0x2E2E2E, 0xF3EEE3, 0xF97316, 0x171512, 0xFFC79A))
WHITE = rgb(0xFFFFFF)


@dataclass(frozen=True)
class Palette:
    paper: QColor
    dot: QColor
    ink: QColor
    card: QColor
    edge: QColor
    cable: QColor
    shine: QColor
    box: QColor

DAY = Palette(*map(rgb, (0xF1EBDF, 0xCFC6B4, 0x171512, 0xFFFDF8, 0xBDB3A0, 0x24211D, 0x8D857A, 0x171512)))
NIGHT = Palette(*map(rgb, (0x0E0E0D, 0x292724, 0xEDE8DD, 0x1D1B19, 0x4A453E, 0x6B645A, 0xA79E90, 0xEDE8DD)))

INKS = [("#171512", "Noir"), ("#8A8378", "Gris"), ("#F3EEE3", "Crème"), ("#D64533", "Rouge"), ("#F97316", "Orange"), ("#E9B93A", "Jaune"),
        ("#5E8C4A", "Vert"), ("#2F8F8B", "Sarcelle"), ("#3B6EA8", "Bleu"), ("#7A5AA0", "Violet"), ("#D4759B", "Rose")]
BRANCHES = ["#D64533", "#3B6EA8", "#5E8C4A", "#E9B93A", "#7A5AA0", "#2F8F8B", "#D4759B", "#F97316"]

FAMILY = "DejaVu Sans Mono"
# Une seule taille de lettre, mise à l'échelle au dessin : l'écran, le PDF et le PNG coupent les lignes au même endroit.
EM = 100


@lru_cache(64)
def mono(size, bold=False, italic=False, strike=False, spacing=0):
    f = QFont(FAMILY)
    f.setStyleHint(QFont.StyleHint.Monospace)
    f.setPixelSize(max(1, round(size)))
    f.setBold(bold)
    f.setItalic(italic)
    f.setStrikeOut(strike)
    f.setHintingPreference(QFont.HintingPreference.PreferNoHinting)
    if spacing: f.setLetterSpacing(QFont.SpacingType.AbsoluteSpacing, spacing)
    return f

@lru_cache(8)
def metrics(bold=False):
    m = QFontMetricsF(mono(EM, bold))
    return m.ascent() / EM, m.height() / EM


class Block:
    """Un texte mis en lignes dans une largeur donnée."""
    def __init__(self, text, size, bold=False, italic=False, strike=False, width=1e6, align=0, gap=2.0, kern=0):
        self.k, self.rows, self.w = size / EM, [], 0.0
        o = QTextOption()
        o.setWrapMode(QTextOption.WrapMode.WrapAtWordBoundaryOrAnywhere)
        # Une ligne grandit pour un émoji ; on garde le pas de la police pour que tout reste aligné.
        self.line, y = metrics(bold)[1] * size + gap, 0
        for para in text.split("\n"):
            t = QTextLayout(para.expandtabs(4), mono(EM, bold, italic, strike, kern / self.k if kern else 0))
            t.setTextOption(o)
            t.beginLayout()
            l = t.createLine()
            while l.isValid():
                l.setLineWidth(max(1, width / self.k))
                used = l.naturalTextWidth()
                l.setPosition(P((width / self.k - used) / 2 if align else 0, y * self.line / self.k))
                self.w = max(self.w, used * self.k)
                y += 1
                l = t.createLine()
            t.endLayout()
            self.rows.append(t)
        self.count = y
        self.h = y * self.line - gap

    def draw(self, p, x, y, color, clip=None):
        p.save()
        if clip is not None: p.setClipRect(R(x, y, 1e5, clip), Qt.ClipOperation.IntersectClip)
        p.translate(x, y)
        p.scale(self.k, self.k)
        p.setPen(color)
        for t in self.rows: t.draw(p, P(0, 0))
        p.restore()


@lru_cache(20000)
def block(*a, **k): return Block(*a, **k)

def write(p, s, x, y, size, color, bold=False, width=None, kern=0):
    """Une ligne, coupée par « … » si elle dépasse `width`. Rend sa largeur."""
    if width is not None and s:
        n = int(width / (block("0", size, bold, kern=kern).w or 1))
        if len(s) > n: s = s[:max(0, n - 1)] + "…"
    b = block(s.replace("\n", " "), size, bold, kern=kern)
    b.draw(p, x, y, color)
    return b.w

def centered(p, s, c, size, color, bold=False, kern=0):
    b = block(s, size, bold, kern=kern)
    b.draw(p, c.x() - b.w / 2, c.y() - b.h / 2, color)

def inset(r, dx, dy=None): return r.adjusted(dx, dx if dy is None else dy, -dx, -(dx if dy is None else dy))
def rounded(r, k):
    p = QPainterPath()
    p.addRoundedRect(r, k, k)
    return p
def rect_path(r):
    p = QPainterPath()
    p.addRect(r)
    return p
def poly(*pts):
    p = QPainterPath(P(*pts[0]))
    for q in pts[1:]: p.lineTo(P(*q))
    p.closeSubpath()
    return p
def disc(p, c, r, color):
    p.setPen(Qt.PenStyle.NoPen)
    p.setBrush(color)
    p.drawEllipse(c, r, r)
    p.setBrush(Qt.BrushStyle.NoBrush)
