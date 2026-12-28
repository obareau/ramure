"""Dessine la carte. Le même code sert à l'écran, au PDF et au PNG."""
import math
from collections import namedtuple
from dataclasses import dataclass, field
from functools import lru_cache

from PyQt6.QtCore import QBuffer, QIODevice, QMarginsF, QPointF as P, QRectF as R, QSizeF, Qt
from PyQt6.QtGui import QColor, QImage, QPageLayout, QPageSize, QPainter, QPainterPath, QPdfWriter, QPen, QPolygonF, QRadialGradient

from . import patch, pictures, sound, stamps
from .canon import vault
from .dice import Gauge
from .layout import CLOUD, Layout
from .motif import Motif
from .rundown import clock
from .theme import ACCENT, CREAM, DARK, DAY, NIGHT, SHINE, WHITE, alpha, block, centered, contrast, css, disc, inset, luminance, poly, rect_path, rounded, rgb

Style = namedtuple("Style", "size bold padx pady strip width")
STYLES = (Style(17, True, 18, 17, 18, 300), Style(13, True, 13, 10, 12, 250), Style(12, False, 11, 7, 0, 270), Style(11.5, False, 8, 4, 0, 290))
Row = namedtuple("Row", "index text gauge")
Plug = namedtuple("Plug", "jack hole name")
Hook = namedtuple("Hook", "rect side tip")
RED, STEEL, NIGHTISH = rgb(0xC93A28), rgb(0x8D857A), rgb(0x0E0E0D)


def style(depth): return STYLES[min(depth, 3)]

@dataclass
class Parts:
    """Où tombe chaque morceau d'une idée, depuis le coin haut gauche de son cadre (sans la bande tramée)."""
    size: tuple = (0, 0)
    picture: R = field(default_factory=R)
    marks: P = field(default_factory=P)
    text: R = field(default_factory=R)
    detail: R = field(default_factory=R)
    table: R = field(default_factory=R)
    trail: P = field(default_factory=P)
    wave: R = field(default_factory=R)
    canon: R = field(default_factory=R)
    rows: list = field(default_factory=list)
    jacks: list = field(default_factory=list)


def font_size(i, depth): return i.look.size if i.look.size is not None else style(depth).size
def is_bold(i, depth): return style(depth).bold if i.look.bold is None else i.look.bold

def lay(i, depth, s, small=False):
    if small: return block(s, max(8, font_size(i, depth) * 0.82), width=style(depth).width)
    return block(s, font_size(i, depth), is_bold(i, depth), bool(i.look.italic), i.done, style(depth).width)

def line(t): return f"{t.name} : {t.value}" if t.name else t.value
def shown(i): return "Idée" if not i.text and not i.picture else i.text
def strip(i, depth):
    """La bande tramée n'habille que les boîtiers du centre et des branches principales."""
    return style(depth).strip if i.look.shape is None else 0
def chip(s): return math.ceil(block(clock(s), 9.5, True).w) + 9

_parts = {}
def parts(i, depth):
    l = i.look
    key = (i.text, i.detail, min(depth, 3), len(i.icons), i.lamp, bool(i.note), bool(i.link), l.shape, l.bold, l.italic, l.size, l.fill is None, i.picture, tuple(i.attributes), i.time, i.sound is None, i.canon is None)
    p = _parts.get(key)
    if p: return p
    if len(_parts) > 20000: _parts.clear()
    st = style(depth)
    def measure(s, small):
        if not s: return 0, 0
        b = lay(i, depth, s, small)
        return math.ceil(b.w) + 1, math.ceil(b.h)
    tw, th = measure(shown(i), False)
    tw, th = max(tw, 14), max(th, 2 if i.picture else 14)
    dw, dh = measure(i.detail, True)
    aw, ah, rows = 0, 0, []
    for k, t in enumerate(i.attributes):
        if patch.side(t) is not None: continue
        w, h = measure(line(t), True)
        g = R(w + 8, ah + h / 2 - 4.5, 64, 9) if Gauge.read(t.value) else None
        rows.append(Row(k, R(0, ah, w, h), g))
        aw, ah = max(aw, w + (72 if g else 0)), ah + h + 2
    # Les prises : entrées à gauche, sorties à droite, comme sur une façade.
    jacks = patch.jacks(i)
    names = [measure(j.name, True) for j in jacks]
    pitch = max(16, max((h for _, h in names), default=0) + 4)
    def wide(out): return max((w + 20 for j, (w, _) in zip(jacks, names) if j.out == out), default=0)
    bay = wide(False) + wide(True) + (16 if wide(False) and wide(True) else 0), pitch * max(sum(j.out for j in jacks), sum(not j.out for j in jacks))
    boxed = l.shape not in (None, "bare") or l.fill is not None
    padx = max(st.padx, 10 if boxed else 0) + (9 if l.shape in ("capsule", "hexagon") else 0)
    pady = max(st.pady, 6 if boxed else 0)
    lead = (17 if i.lamp else 0) + len(i.icons) * 18
    trail = (18 if i.note else 0) + (18 if i.link else 0) + (chip(i.time) + 5 if i.time is not None else 0) + (19 if i.canon else 0)
    row, (pw, ph) = max(th, 16 if lead + trail else 0), (i.picture.width, i.picture.height) if i.picture else (0, 0)
    inner = max(lead + tw + trail, dw, aw, bay[0], pw, 150 if i.sound else 0)
    p, y = Parts(), pady
    if i.picture: p.picture = R(padx + (inner - pw) / 2, y, pw, ph); y += ph + 5
    p.marks, p.text, p.trail = P(padx, y + row / 2), R(padx + lead, y + (row - th) / 2, tw, th), P(padx + lead + tw + 4, y + row / 2)
    p.canon = R(p.trail.x() + trail - 17, y + row / 2 - 7, 14, 14)
    y += row
    if i.sound: p.wave = R(padx, y + 5, inner, 20); y += 25
    if dh: p.detail = R(padx, y + 3, dw, dh); y += dh + 3
    if rows: p.table, p.rows = R(padx, y + 6, aw, ah), rows; y += ah + 6
    if jacks:
        y += 7
        n = [0, 0]
        for j, (w, h) in zip(jacks, names):
            mid, x = y + (n[j.out] + 0.5) * pitch, padx + inner - 6 if j.out else padx + 6
            n[j.out] += 1
            p.jacks.append(Plug(j, P(x, mid), R(x - 11 - w if j.out else x + 11, mid - h / 2, w, h)))
        y += bay[1]
    p.size = inner + padx * 2 + strip(i, depth) * (2 if depth == 0 else 1), y + pady
    _parts[key] = p
    return p

def size(i, depth): return parts(i, depth).size


# où cliquer

def origin(n, f): return P(f.x() + (strip(n.idea, n.depth) if n.depth == 0 or n.side > 0 else 0), f.y())
def part(n, f, name): return getattr(parts(n.idea, n.depth), name).translated(origin(n, f))
def grip(n, f):
    """Poignée pour agrandir l'image, au coin bas droit."""
    r = part(n, f, "picture")
    return R(r.right() - 9, r.bottom() - 9, 14, 14)
def link_rect(n, f):
    t = parts(n.idea, n.depth).trail + origin(n, f)
    return R(t.x(), t.y() - 8, 16, 16)
def note_rect(n, f): return link_rect(n, f).translated(18 if n.idea.link else 0, 0)
def gauge_at(m, n, f):
    """L'attribut dont la jauge est sous `m`, et le sens du clic : moitié gauche −1, moitié droite +1."""
    p = parts(n.idea, n.depth)
    for r in p.rows:
        g = r.gauge and r.gauge.translated(origin(n, f) + p.table.topLeft())
        if g and inset(g, -2, -3).contains(m): return r.index, -1 if m.x() < g.center().x() else 1
    return None
def hole(j, n, f): return next((k.hole + origin(n, f) for k in parts(n.idea, n.depth).jacks if k.jack == j), None)
def jack_at(m, n, f):
    """La prise sous `m`, œillet ou nom."""
    q = m - origin(n, f)
    return next((k.jack for k in parts(n.idea, n.depth).jacks if k.name.united(R(k.hole.x() - 8, k.hole.y() - 8, 16, 16)).contains(q)), None)
def knob(n, f):
    """Pastille au bout d'une idée : + pour ajouter, − ou un nombre pour replier et déplier."""
    o, w = n.out(f), len(str(n.hidden)) * 7 + 13 if n.hidden else 18
    return R(o.x() + 5 if n.side > 0 else o.x() - 5 - w, o.y() - 9, w, 18)


# couleurs

def ground(n, pal):
    """Le fond derrière le texte, s'il y en a un."""
    c, s = css(n.idea.look.fill), n.idea.look.shape
    if c: return c
    if s is None: return pal.box if n.depth < 2 else pal.card if n.depth == 2 else None
    return None if s == "bare" else pal.card
def ink(n, pal):
    """La couleur demandée si elle se lit sur ce fond, sinon noir ou crème."""
    g, c = ground(n, pal) or pal.paper, css(n.idea.look.ink)
    if c and contrast(c, g) > 1.7: return c
    return DARK if luminance(g) > 0.3 else CREAM


# formes

class Curve:
    def __init__(self, a, k, b): self.a, self.k, self.b = a, k, b
    def at(self, t):
        u = 1 - t
        return self.a * (u * u) + self.k * (2 * u * t) + self.b * (t * t)
    def distance(self, p): return min(math.hypot(q.x() - p.x(), q.y() - p.y()) for q in (self.at(k / 40) for k in range(41)))
    def path(self, off=0):
        d = P(0, off)
        p = QPainterPath(self.a + d)
        p.quadTo(self.k + d, self.b + d)
        return p

def bow(a, b):
    """Une courbe qui passe au large, du côté opposé au centre, pour ne pas suivre les câbles."""
    p, q = a.center(), b.center()
    d, mid = max(1, math.hypot(q.x() - p.x(), q.y() - p.y())), (p + q) / 2
    n = P(-(q.y() - p.y()) / d, (q.x() - p.x()) / d)
    if n.x() * mid.x() + n.y() * mid.y() < 0: n = -n
    k = mid + n * (min(260, d * 0.3) + abs(n.x()) * max(a.width(), b.width()) * 0.9)
    def edge(r):
        r, c = inset(r, -5), r.center()
        dx, dy = k.x() - c.x(), k.y() - c.y()
        return c + P(dx, dy) * min(math.inf if abs(dx) < 0.01 else r.width() / 2 / abs(dx), math.inf if abs(dy) < 0.01 else r.height() / 2 / abs(dy), 1)
    return Curve(edge(a), k, edge(b))

def hang(a, b):
    """Un câble de patch pend sous son poids."""
    return Curve(a, (a + b) / 2 + P(0, min(190, 30 + math.hypot(b.x() - a.x(), b.y() - a.y()) * 0.36)), b)

def pen(color, w, cap=Qt.PenCapStyle.FlatCap, dash=None):
    q = QPen(color, w, Qt.PenStyle.SolidLine, cap, Qt.PenJoinStyle.RoundJoin)
    if dash: q.setDashPattern([d / w for d in dash])
    return q
ROUND = Qt.PenCapStyle.RoundCap

def draw_patch(p, v, color, on, scale):
    if on: p.strokePath(v.path(), pen(alpha(ACCENT, 0.55), max(9, 5 / scale), ROUND))
    if scale > 0.35: p.strokePath(v.path(4), pen(QColor(0, 0, 0, 46), 4, ROUND))
    p.strokePath(v.path(), pen(DARK, 4.6, ROUND))
    p.strokePath(v.path(), pen(color, 3.2, ROUND))
    if scale > 0.35: p.strokePath(v.path(-0.8), pen(QColor(255, 255, 255, 128), 0.8, ROUND))
    for q in (v.a, v.b):
        for r, c in ((5.6, DARK), (4.2, color), (1.6, CREAM)): disc(p, q, r, c)

def draw_arrow(p, v, color, width, both, dashed):
    p.strokePath(v.path(), pen(color, width, ROUND, (6, 5) if dashed else None))
    def head(tip, back):
        r, l = math.atan2(tip.y() - back.y(), tip.x() - back.x()), 9 + width
        p.fillPath(poly((tip.x(), tip.y()), *((tip.x() - l * math.cos(r + s), tip.y() - l * math.sin(r + s)) for s in (0.42, -0.42))), color)
    head(v.b, v.at(0.92))
    if both: head(v.a, v.at(0.08))

def _cord(p, make, width, color, shine, scale, cap):
    if width > 2 and scale > 0.35: p.strokePath(make(width * 0.7), pen(QColor(0, 0, 0, 33), width, cap))
    p.strokePath(make(0), pen(color, max(width, 0.8 / scale), cap))
    if width > 2 and scale > 0.35: p.strokePath(make(-width * 0.18), pen(shine, width * 0.2, cap))

def cable(p, a, b, width, color, shine, scale, upright=False):
    """Un câble souple : il part et arrive à l'horizontale ; les gros pendent un peu selon leur longueur."""
    d = b - a
    dx, dy = (0, d.y() * 0.55) if upright else (d.x() * 0.55, 0)
    sag = min(16, math.hypot(d.x(), d.y()) * 0.05) if width > 2 and not upright else 0
    def make(off):
        q = QPainterPath(P(a.x(), a.y() + off))
        q.cubicTo(a.x() + dx, a.y() + dy + sag + off, b.x() - dx, b.y() - dy + sag + off, b.x(), b.y() + off)
        return q
    _cord(p, make, width, color, shine, scale, Qt.PenCapStyle.FlatCap)

def draw_brace(p, h, width, color, shine, scale):
    edge = h.rect.right() if h.side > 0 else h.rect.left()
    near, spine, top, low, x, y = edge + h.side * 6, edge + h.side * 14, h.rect.top(), h.rect.bottom(), h.tip.x(), h.tip.y()
    r = min(8, (y - top) / 2, (low - y) / 2)
    def make(o):
        q = QPainterPath(P(near, top + o))
        q.quadTo(spine, top + o, spine, top + r + o)
        q.lineTo(spine, y - r + o)
        q.quadTo(spine, y + o, x, y + o)
        q.quadTo(spine, y + o, spine, y + r + o)
        q.lineTo(spine, low - r + o)
        q.quadTo(spine, low + o, near, low + o)
        return q
    _cord(p, make, width, color, shine, scale, ROUND)

def ends(p, pf, n, nf):
    """D'où part et où arrive le câble. Une idée posée juste au-dessus ou au-dessous de son parent se branche par le haut ou le bas."""
    a, b = P(pf.right() if n.side > 0 else pf.left(), pf.center().y()), n.into(nf)
    if n.idea.spot is None or (b.x() - a.x()) * n.side >= 12 or not (nf.top() > pf.bottom() or nf.bottom() < pf.top()): return a, b, False
    below = nf.center().y() > pf.center().y()
    return P(pf.center().x(), pf.bottom() if below else pf.top()), P(nf.center().x(), nf.top() if below else nf.bottom()), True

def outline(n, f):
    s = n.idea.look.shape
    if s == "capsule": return rounded(f, min(f.width(), f.height()) / 2)
    if s == "rect": return rect_path(f)
    if s == "hexagon":
        e, a, b, c, d, m = min(12, f.width() / 4), f.left(), f.right(), f.top(), f.bottom(), f.center().y()
        return poly((a + e, c), (b - e, c), (b, m), (b - e, d), (a + e, d), (a, m))
    return rounded(f, min(9 if n.depth == 0 else 6 if n.depth == 1 else 4, f.height() / 2, f.width() / 2))

@lru_cache(4000)
def _weave(text, cols, rows, cell):
    """Les points voisins sont réunis en un seul trait : moins à dessiner, et pas de jour entre eux."""
    out, run = [], None
    for x, y in Motif(text).dots(cols, rows):
        if run and run[1] == y and run[0] + run[2] == x: run[2] += 1
        else:
            run = [x, y, 1]
            out.append(run)
    return [R(x * cell, y * cell, n * cell, cell) for x, y, n in out]

def weave(p, text, r, color, cell=2):
    """Trame Bayer tirée du titre : chaque branche a la sienne, toujours la même."""
    cols, rows = int(r.width() / cell), math.ceil(r.height() / cell)
    if cols < 1 or rows < 1: return
    p.save()
    p.translate(r.topLeft())
    p.setPen(Qt.PenStyle.NoPen)
    p.setBrush(color)
    p.drawRects(_weave(text, cols, rows, cell))
    p.restore()

def paper(p, r, pal, scale):
    """Papier pointé, dessiné en coordonnées de la carte."""
    p.fillRect(r, pal.paper)
    step = 24
    while step * scale < 14: step *= 2
    first, y = math.ceil(r.left() / step) * step, math.ceil(r.top() / step) * step
    row = QPolygonF([P(first + k * step, 0) for k in range(max(0, int((r.right() - first) / step) + 1))])
    p.save()
    p.setPen(QPen(pal.dot, 1.6 / max(scale, 0.6), Qt.PenStyle.SolidLine, Qt.PenCapStyle.SquareCap))
    p.translate(0, y)
    while y < r.bottom():
        p.drawPoints(row)
        p.translate(0, step)
        y += step
    p.restore()

def draw_canon(p, s, r, color):
    """Le voyant : losange plein, conforme ; creux, pas encore canonique ; carré rouge, à revoir."""
    c, k = r.center(), r.width() / 2 - 1.5
    if s.off:
        p.fillPath(rounded(inset(r, 0.5), 3), RED)
        centered(p, "?" if s.kind == "missing" else "≠", c, 11, WHITE, True)
        return
    q = poly((c.x(), c.y() - k), (c.x() + k, c.y()), (c.x(), c.y() + k), (c.x() - k, c.y()))
    if s.kind == "ok": p.fillPath(q, alpha(color, 0.85))
    else: p.strokePath(q, pen(alpha(color, 0.35 if s.kind == "unknown" else 0.85), 1.4))


class Renderer:
    def __init__(self, layout, palette=DAY, images=None, arrows=()):
        self.layout, self.palette, self.images, self.arrows = layout, palette, images or {}, arrows
        self.frames, self.fades, self.arrow_fades = {}, {}, {}
        self.home = self.playing = self.arrow = self.selected = self.hovered = self.editing = self.hits = self.clip = None
        self.paused, self.progress, self.chosen, self.lifted, self.scale = False, 0, (), (), 1
        # Mode patch : l'arbre s'efface derrière les câbles. Pendant un récit : ni poignée ni pastille.
        self.patching = self.telling = False

    @staticmethod
    def of(m, night=False): return Renderer(Layout(m, size), NIGHT if night else DAY, m.images, m.arrows)

    def frame(self, n): return self.frames.get(n.id) or n.frame

    def draw(self, p):
        p.setRenderHints(QPainter.RenderHint.Antialiasing | QPainter.RenderHint.TextAntialiasing | QPainter.RenderHint.SmoothPixmapTransform)
        lay, fades, clip = self.layout, self.fades, self.clip
        self.clouds(p)
        lit, walk = set(), lay.get(self.selected)
        while walk:
            lit.add(walk.id)
            walk = lay.get(walk.parent)
        hooks = self.hooks()
        # Les câbles d'abord, le chemin allumé par-dessus les autres.
        for up in (False, True):
            for n in lay.nodes:
                if (n.id in lit) != up or fades.get(n.id) == 0 or not n.parent: continue
                q, h = lay.get(n.parent), hooks.get(n.id)
                on = up and not self.patching
                color, shine = (ACCENT, SHINE) if on else (self.cord(n), self.palette.shine if n.edge is None else QColor(255, 255, 255, 115))
                if h: a, b, upright, box = h.tip, n.into(self.frame(n)), False, h.rect
                else: (a, b, upright), box = ends(q, self.frame(q), n, self.frame(n)), R()
                if clip and not inset(box.united(R(a, b).normalized().adjusted(0, 0, 1, 1)), -30).intersects(clip): continue
                p.setOpacity(self.alpha(n) * (0.28 if self.patching else 1))
                if h:
                    w = 3.6 if n.depth == 1 else 2.2
                    draw_brace(p, h, w, color, shine, self.scale)
                else: w = 5 if n.depth == 1 else 3.2 if n.depth == 2 else 1.8
                cable(p, a, b, w, color, shine, self.scale, upright)
        for n in lay.nodes:
            f = self.frame(n)
            if fades.get(n.id) == 0 or (clip and not inset(f, -40, -20).intersects(clip)): continue
            p.save()
            p.setOpacity(self.alpha(n))
            self.node(p, n, f, n.id in lit)
            p.restore()
        p.setOpacity(1)
        for a in self.arrows: self.draw_link(p, a)
        p.setOpacity(1)

    def cord(self, n): return css(n.edge) or self.palette.cable
    def alpha(self, n):
        return self.fades.get(n.id, 1) * (0.25 if n.id in self.lifted else 1) * (0.22 if self.hits is not None and n.id not in self.hits else 1)

    def areas(self, dy):
        """Le cadre de chaque branche. Les enfants suivent toujours leur parent : à rebours, chacune est complète avant de compter."""
        area = {}
        for n in reversed(self.layout.nodes):
            r = self.frame(n)
            if n.id in area: r = r.united(area[n.id])
            if n.idea.cloud: r = inset(r, -CLOUD, dy)
            area[n.id] = r
            if n.parent: area[n.parent] = area[n.parent].united(r) if n.parent in area else r
        return area

    def hooks(self):
        """Les accolades telles qu'elles sont à l'écran : ce qu'elles réunissent, leur côté, et leur pointe tournée vers le résumé."""
        if not self.layout.braces: return {}
        area, out = self.areas(0), {}
        for id, b in self.layout.braces.items():
            n, r = self.layout.get(id), R()
            for k in b.inside: r = r.united(area.get(k, R()))
            if not n or r.isNull(): continue
            play = min(12, r.height() / 2)
            y = min(max(self.frame(n).center().y(), r.top() + play), r.bottom() - play)
            out[id] = Hook(r, b.side, P((r.right() if b.side > 0 else r.left()) + b.side * 22, y))
        return out

    def clouds(self, p):
        if not any(n.idea.cloud for n in self.layout.nodes): return
        area = self.areas(-CLOUD + 2)
        for n in self.layout.nodes:
            c = css(n.idea.cloud)
            if not c or self.fades.get(n.id) == 0: continue
            r = area[n.id]
            q = rounded(r, min(16, r.height() / 2))
            p.setOpacity(self.alpha(n))
            p.fillPath(q, alpha(c, 0.16))
            p.strokePath(q, pen(alpha(c, 0.8), 1.4, ROUND, (2, 4)))
        p.setOpacity(1)

    # flèches

    def curve(self, a):
        lay = self.layout
        f, t = lay.cover.get(a.frm, a.frm), lay.cover.get(a.to, a.to)
        n, q = lay.get(f), lay.get(t)
        # Un module peut se brancher sur lui-même ; deux bouts cachés dans la même branche repliée, non.
        if not n or not q or (f == t and not (a.kind and f == a.frm and t == a.to)): return None
        if not a.kind: return bow(self.frame(n), self.frame(q))
        def end(n, id, name, out):
            r = self.frame(n)
            return (hole(patch.Jack(name, out), n, r) if name and n.id == id else None) or P(r.center().x(), r.bottom())
        return hang(end(n, a.frm, a.plug, True), end(q, a.to, a.socket, False))

    def draw_link(self, p, a):
        v = self.curve(a)
        if not v: return
        on, touches, own = a.id == self.arrow, self.selected in (a.frm, a.to), css(a.color)
        dim = self.hits is not None and a.frm not in self.hits and a.to not in self.hits
        p.setOpacity((0.2 if dim else 0.3 if self.patching and not a.kind else 1) * self.arrow_fades.get(a.id, 1))
        if a.kind: draw_patch(p, v, own or css(patch.CSS[a.kind]), on, self.scale)
        else: draw_arrow(p, v, ACCENT if on else alpha(own or self.palette.ink, 1 if touches else 0.65), 2.2 if on or touches else 1.5, a.both, True)
        # En mode patch, chaque câble dit ce qu'il porte : la couleur ne suffit pas.
        label = " ".join(s for s in (a.kind.upper() if a.kind and (self.patching or on) else "", a.label) if s)
        if label and self.scale > 0.3:
            b, m = block(label, 10.5, on), v.at(0.5)
            r = R(m.x() - b.w / 2 - 5, m.y() - b.h / 2 - 2, b.w + 10, b.h + 4)
            p.fillPath(rounded(r, 4), self.palette.paper)
            b.draw(p, r.x() + 5, r.y() + 2, ACCENT if on else self.palette.ink)

    # une idée

    def shadow(self, p, n, f, heavy):
        """Une ombre douce, en quelques couches : elle reste vectorielle dans le PDF."""
        drop, blur, a, many = (3, 5, 0.26, 5) if heavy else (1.5, 1.5, 0.16, 2)
        for k in range(many):
            e = blur * (1 - 2 * k / many) * 0.8
            if f.height() + 2 * e > 2: p.fillPath(outline(n, inset(f, -e).translated(0, drop)), QColor(0, 0, 0, int(255 * a / many * 1.15)))

    def node(self, p, n, f, lit):
        i, pal, scale, depth = n.idea, self.palette, self.scale, n.depth
        chosen, shape, under = n.id == self.selected or n.id in self.chosen, outline(n, f), ground(n, pal)
        # Prise jack, là où le câble arrive.
        if 0 < depth < 3 and under:
            j, (w, h) = n.into(f), (11, 10) if depth == 1 else (7, 7)
            plug, q = R(j.x() - w if n.side > 0 else j.x(), j.y() - h / 2, w, h), self.layout.get(n.parent)
            if i.spot and n.id not in self.layout.braces and q:
                _, b, upright = ends(q, self.frame(q), n, f)
                if upright: plug = R(b.x() - h / 2, b.y() - w if b.y() < f.center().y() else b.y(), h, w)
            p.fillRect(plug, ACCENT if lit else self.cord(n))
        if under:
            heavy = i.look.shape is None and depth < 2
            if scale > 0.35 and (heavy or i.look.shape != "rect"): self.shadow(p, n, f, heavy)
            p.fillPath(shape, under)
            if not heavy: p.strokePath(shape, pen(css(n.edge) or pal.edge, 1))
        elif chosen or n.id == self.editing: p.fillPath(shape, pal.card)

        band = strip(i, depth)
        if band and scale > 0.3:
            p.save()
            p.setClipPath(shape, Qt.ClipOperation.IntersectClip)
            c = css(n.edge) or ACCENT
            if depth == 0 or n.side > 0: weave(p, i.text, R(f.x(), f.y(), band, f.height()), c)
            if depth == 0 or n.side < 0: weave(p, i.text, R(f.right() - band, f.y(), band, f.height()), c)
            p.restore()

        full, o, at = ink(n, pal), origin(n, f), parts(i, depth)
        soft = alpha(full, 0.5 if i.done else 1)
        if i.picture:
            r = at.picture.translated(o)
            img = pictures.image(i.picture.id, self.images, r.width() * scale * p.device().devicePixelRatioF())
            if img:
                a = p.opacity()
                p.setOpacity(a * (0.5 if i.done else 1))
                p.drawImage(r, img, R(img.rect()))
                p.setOpacity(a)
            else: p.fillRect(r, alpha(full, 0.15))
            if n.id == self.selected and not self.telling:
                g = grip(n, f)
                p.fillPath(rounded(g, 3), ACCENT)
                p.setPen(pen(WHITE, 1.4))
                p.drawLine(P(g.left() + 4, g.bottom() - 4), P(g.right() - 4, g.top() + 4))

        def write(s, r, small, col):
            if not s: return
            # De très loin, une ligne tient lieu de texte.
            if font_size(i, depth) * scale * (0.82 if small else 1) < 3.5: p.fillRect(R(r.x(), r.center().y() - 2, r.width(), 4), alpha(col, 0.45 * col.alphaF()))
            else: lay(i, depth, s, small).draw(p, r.x(), r.y(), col)
        if n.id != self.editing: write(shown(i), at.text.translated(o), False, soft if i.text else alpha(full, 0.4))
        write(i.detail, at.detail.translated(o), True, alpha(full, 0.72))
        if at.rows:
            r = at.table.translated(o)
            p.fillRect(R(r.x(), r.y() - 3, r.width(), 0.8), alpha(full, 0.35))
            for row in at.rows:
                t = i.attributes[row.index]
                write(line(t), row.text.translated(r.topLeft()), True, alpha(full, 0.72))
                if not row.gauge: continue
                g, v = row.gauge.translated(r.topLeft()), Gauge.read(t.value)
                # Peu de crans : un segment chacun, comme une horloge de menace. Beaucoup : une barre pleine.
                many = v.top if v.top <= 12 else 1
                w = g.width() / many
                p.setPen(pen(alpha(full, 0.55), 0.8))
                for k in range(many):
                    c = R(g.x() + k * w, g.y(), w - (1.5 if many > 1 else 0), g.height())
                    got = float(k < v.now) if many > 1 else v.now / v.top
                    if got: p.fillRect(R(c.x(), c.y(), c.width() * got, c.height()), ACCENT)
                    p.drawRect(c)
        for k in at.jacks:
            write(k.jack.name, k.name.translated(o), True, alpha(full, 0.8))
            # Entrée : écrou clair. Sortie : écrou plein, cerclé, comme les sorties inversées d'une façade.
            for r, c in ((6, full if k.jack.out else alpha(full, 0.35)), (4.4, STEEL), (2.6, NIGHTISH)): disc(p, k.hole + o, r, c)
        s = vault.state(i)
        if s and scale > 0.3: draw_canon(p, s, at.canon.translated(o), full)
        x, my = o.x() + at.marks.x(), o.y() + at.marks.y()
        if i.lamp:
            c = P(x + 5.5, my)
            g = QRadialGradient(c, 9)
            g.setColorAt(0.3, alpha(ACCENT, 0.5))
            g.setColorAt(1, alpha(ACCENT, 0))
            p.setPen(Qt.PenStyle.NoPen)
            p.setBrush(g)
            p.drawEllipse(c, 9, 9)
            disc(p, c, 4.5, ACCENT)
            disc(p, c + P(-1, -1.5), 1.5, QColor(255, 255, 255, 178))
            x += 17
        if scale > 0.2:
            for name in i.icons:
                stamps.draw(p, name, R(x, my - 7.5, 15, 15), full)
                x += 18
        if scale > 0.3:
            p.setPen(pen(alpha(full, 0.65 * soft.alphaF()), 1.3))
            if i.link:
                r = inset(link_rect(n, f), 4)
                p.drawLine(r.bottomLeft(), r.topRight())
                p.drawPolyline(QPolygonF([P(r.left() + 2, r.top()), r.topRight(), P(r.right(), r.bottom() - 2)]))
            if i.note:
                r = inset(note_rect(n, f), 2.5, 4)
                for k in range(3):
                    y = r.top() + k * r.height() / 2
                    p.drawLine(P(r.left(), y), P(r.center().x() if k == 2 else r.right(), y))
        if i.sound and scale > 0.2:
            on = self.playing == n.id
            sound.draw(p, at.wave.translated(o), sound.waves.get(i.sound, self.home), on and not self.paused, self.progress if on else 0, full)
        if i.time is not None and scale > 0.3:
            # Pleine quand on l'a fixée, en creux quand elle vient du son.
            r = R(note_rect(n, f).x() + (18 if i.note else 0) + 2, my - 7, chip(i.time), 14)
            q = rounded(inset(r, 0.5), 3)
            if i.seconds is not None: p.fillPath(q, alpha(full, 0.14))
            p.strokePath(q, pen(alpha(full, 0.4), 0.8))
            centered(p, clock(i.time), r.center(), 9.5, alpha(full, 0.85), True)
        if n.veiled:
            # Le voile : des hachures et un liseré coupé, sans gêner la lecture.
            p.save()
            p.setClipPath(shape, Qt.ClipOperation.IntersectClip)
            p.setPen(pen(alpha(full, 0.2), 1.6))
            x = f.left() - f.height()
            while x < f.right():
                p.drawLine(P(x, f.bottom()), P(x + f.height(), f.top()))
                x += 7
            p.restore()
            p.strokePath(outline(n, inset(f, -1)), pen(alpha(full, 0.45 if not under or depth == 1 else 0.7), 1.4, dash=(5, 4)))
            if i.secret and scale > 0.3: stamps.eye(p, R(f.center().x() - 8, f.y() - 9, 17, 13), pal.paper)
        if chosen: p.strokePath(outline(n, inset(f, -3.5)), pen(ACCENT, max(2, 1.5 / scale)))
        # Pastille.
        hot = not self.telling and n.id in (self.selected, self.hovered)
        if not n.hidden and not (hot and depth > 0 and not self.editing): return
        k = knob(n, f)
        q = rounded(k, 9)
        p.fillPath(q, ACCENT if n.hidden else pal.card)
        p.strokePath(q, pen(ACCENT, 1.5))
        centered(p, str(n.hidden) if n.hidden else "−" if n.id in self.layout.parents else "+", k.center(), 10.5 if n.hidden else 13, DARK if n.hidden else ACCENT, True)

    # export

    @property
    def area(self):
        """Toute la carte, flèches et nuages compris, avec une marge."""
        r = inset(self.layout.bounds, -CLOUD * 2)
        for a in self.arrows:
            v = self.curve(a)
            if v:
                for k in range(11):
                    q = v.at(k / 10)
                    r = r.united(R(q.x() - 20, q.y() - 14, 40, 28))
        return R(inset(r, -40).toAlignedRect())

    def fit(self, p, box):
        """La carte entière, centrée dans `box`."""
        a = self.area
        k = min(box.width() / a.width(), box.height() / a.height())
        p.translate(box.center() - a.center() * k)
        p.scale(k, k)
        self.draw(p)

    def page(self, p):
        a = self.area
        p.translate(-a.topLeft())
        paper(p, a, self.palette, 1)
        self.draw(p)

    def pdf(self, title="Ramure"):
        b, a = QBuffer(), self.area
        b.open(QIODevice.OpenModeFlag.WriteOnly)
        w = QPdfWriter(b)
        w.setTitle(title)
        w.setCreator("Ramure")
        w.setResolution(1200)
        w.setPageLayout(QPageLayout(QPageSize(QSizeF(a.width(), a.height()), QPageSize.Unit.Point, "Carte", QPageSize.SizeMatchPolicy.ExactMatch), QPageLayout.Orientation.Portrait, QMarginsF()))
        p = QPainter()
        if not p.begin(w): return None
        p.scale(1200 / 72, 1200 / 72)
        self.page(p)
        p.end()
        return bytes(b.data())

    def image(self, k=None):
        # Deux fois la taille, moins si la carte est immense.
        a = self.area
        k = k or min(2, 14000 / max(a.width(), a.height()))
        i = QImage(max(1, int(a.width() * k)), max(1, int(a.height() * k)), QImage.Format.Format_RGB32)
        i.fill(self.palette.paper)
        p = QPainter(i)
        p.scale(k, k)
        self.page(p)
        p.end()
        return i
    def png(self): return pictures.encode(self.image())
