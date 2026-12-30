"""Lecture et écriture des formats des autres : Freeplane, OPML, Markdown, texte indenté, page web."""
import os
import re
from urllib.parse import quote, unquote, urlparse
from xml.parsers import expat

from . import pictures, sound, stamps
from .model import SIGNALS, Arrow, Attribute, Canon, Failure, Idea, Look, MindMap, NamedStyle, Picture, Spot, b64, lines
from .rundown import clock, parse as duration
from .system import from_uri, remote, to_uri
from .theme import css

FOREIGN = ("mm", "opml", "md", "markdown", "txt")
RATIO = 1.15  # le 10 de Freeplane vaut à peu près notre 11,5
SHAPE = {"bare": "fork", "card": "bubble", "rect": "rectangle", "capsule": "oval", "hexagon": "narrow_hexagon"}


def read(data, ext, name, folder=None):
    """(carte, {ce que Ramure n'a pas su reprendre : nombre})."""
    if ext.lower() in ("mm", "opml"): return _Tree(data, name, folder).result
    try: s = data.decode("utf-8-sig")
    except UnicodeDecodeError: s = data.decode("latin-1")
    l = outline(s)
    if not l: raise Failure()
    return MindMap(l[0] if len(l) == 1 else Idea(name, l)), {}

def outline(s):
    """Titres Markdown, listes à puces ou simple texte indenté. « > » donne une note, « [x] » une idée faite."""
    flat, heading, indents = [], 0, []
    for raw in lines(s):
        line = raw.replace("\t", "    ")
        t = line.strip()
        if not t: continue
        if t[0] == ">" and flat:
            i = flat[-1][1]
            i.note += ("\n" if i.note else "") + t[1:].strip()
            continue
        m = re.match(r"(#{1,6}) (.*)", t)
        if m:
            heading, indents = len(m[1]), []
            flat.append((heading, Idea(m[2].strip())))
            continue
        indent = len(line) - len(line.lstrip(" "))
        while indents and indents[-1] >= indent: indents.pop()
        indents.append(indent)
        t = re.sub(r"^([-*+•]|\d+[.)])\s+", "", t)
        i = Idea(t)
        if t.lower().startswith("[x] "): i.done, i.text = True, t[4:]
        elif t.startswith("[ ] "): i.text = t[4:]
        flat.append((heading + len(indents), i))
    top, stack = [], []
    for level, i in flat:
        while stack and stack[-1][0] >= level: stack.pop()
        (stack[-1][1].children if stack else top).append(i)
        stack.append((level, i))
    return top

def one_line(s): return " ".join(x.strip() for x in lines(s) if x.strip())
def full_note(i):
    """Détail et note réunis, pour les formats qui n'ont qu'une note."""
    return "\n".join(x for x in [i.detail] + [f"{a.name} : {a.value}" for a in i.attributes] + [i.note] if x)
def plain(i, depth=0): return "\n".join(["\t" * depth + one_line(i.text)] + [plain(k, depth + 1) for k in i.children])

def markdown(root):
    out = []
    def go(i, depth):
        pad, note = "  " * max(0, depth - 2), full_note(i)
        if depth < 2:
            if depth: out.append("")
            out.append("#" * (depth + 1) + " " + one_line(i.text))
            if i.children or note: out.append("")
        else: out.append(pad + "- " + ("[x] " if i.done else "") + one_line(i.text))
        out.extend(("" if depth < 2 else pad + "  ") + "> " + l for l in lines(note) if l)
        if depth < 2 and note and i.children: out.append("")
        for k in i.children: go(k, depth + 1)
    go(root, 0)
    return "\n".join(out) + "\n"

_ESC = {"&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "\n": "&#10;", "\t": "&#9;"}
def escape(s): return "".join(_ESC.get(c) or (c if c >= " " and c not in "\ufffe\uffff" and not "\ud800" <= c <= "\udfff" else "") for c in s)

def opml(root):
    def go(i, pad):
        a, note = f'text="{escape(i.text)}"', full_note(i)
        if note: a += f' _note="{escape(note)}"'
        if i.link: a += f' type="link" url="{escape(i.link)}"'
        if i.done: a += ' _status="checked"'
        if not i.children: return f"{pad}<outline {a}/>\n"
        return f"{pad}<outline {a}>\n" + "".join(go(k, pad + "  ") for k in i.children) + f"{pad}</outline>\n"
    return f'<?xml version="1.0" encoding="UTF-8"?>\n<opml version="2.0">\n  <head><title>{escape(root.text)}</title></head>\n  <body>\n' + go(root, "    ") + "  </body>\n</opml>\n"


def freeplane(m, folder=""):
    """`folder` : nom du dossier d'images écrit à côté du fichier."""
    def rich(kind, t): return f'<richcontent TYPE="{kind}"><html><head/><body>' + "".join(f"<p>{escape(x)}</p>" for x in t.split("\n")) + "</body></html></richcontent>\n"
    def yes(b): return "true" if b else "false"
    def go(i, depth, first=False, loose=False):
        pad, l = "  " * depth, m.look(i, depth)
        a = f'ID="ID_{i.id}" TEXT="{escape(i.text)}"'
        if depth == 1: a += f' POSITION="{"left" if m.two_sided and i.side == -1 else "right"}"'
        if i.folded: a += ' FOLDED="true"'
        if i.link: a += f' LINK="{escape("#ID_" + i.link[1:] if i.link.startswith("#") else i.link)}"'
        if l.ink: a += f' COLOR="{escape(l.ink.lower())}"'
        if l.fill: a += f' BACKGROUND_COLOR="{escape(l.fill.lower())}"'
        if l.shape: a += f' STYLE="{SHAPE[l.shape]}"'
        x = []
        def attribute(n, v): x.append(f'<attribute NAME="{escape(n)}" VALUE="{escape(v)}"/>\n')
        if l.edge: x.append(f'<edge COLOR="{escape(l.edge.lower())}"/>\n')
        if l.bold is not None or l.italic is not None or l.size is not None:
            x.append("<font" + (f' SIZE="{int(l.size / RATIO + 0.5)}"' if l.size is not None else "") + (f' BOLD="{yes(l.bold)}"' if l.bold is not None else "")
                     + (f' ITALIC="{yes(l.italic)}"' if l.italic is not None else "") + "/>\n")
        if i.cloud: x.append(f'<cloud COLOR="{escape(i.cloud.lower())}" SHAPE="ROUND_RECT"/>\n')
        if first: x.append('<hook NAME="FirstGroupNode"/>\n')
        if i.gathers: x.append('<hook NAME="SummaryNode"/>\n')
        if loose: attribute("accolade", " ".join("ID_" + g for g in i.gathers))
        x += [f'<icon BUILTIN="{escape(n)}"/>\n' for n in (["button_ok"] if i.done else []) + (["yes"] if i.lamp else []) + i.icons]
        for t in i.attributes: attribute(t.name, t.value)
        # Freeplane ne connaît rien de ce qui suit : des attributs le gardent, et Ramure les relit.
        if i.secret: attribute("voile", "oui")
        if i.spot: attribute("place", f"{int(i.spot.x)} {int(i.spot.y)} {'gauche' if i.spot.left else 'droite'}")
        if i.canon: attribute("canon", i.canon.path + "#" + i.canon.mark)
        if i.seconds is not None: attribute("durée", clock(i.seconds))
        if i.sound: attribute("son", to_uri(i.sound.path))
        if i.picture and i.picture.id in m.images:
            d = m.images[i.picture.id]
            w = pictures.size(d)[0]
            x.append(f'<hook URI="{escape(quote(folder + "/" + i.picture.id + "." + pictures.ext(d)))}" SIZE="{i.picture.width / w if w else 1}" NAME="ExternalObject"/>\n')
        if i.detail: x.append(rich("DETAILS", i.detail))
        if i.note: x.append(rich("NOTE", i.note))
        for r in m.arrows:
            if r.frm != i.id: continue
            label = " ".join(s for s in (f"[{r.kind}]" if r.kind else "", r.label) if s)
            x.append(f'<arrowlink DESTINATION="ID_{r.to}" STARTARROW="{"DEFAULT" if r.both else "NONE"}" ENDARROW="DEFAULT"' + "".join(
                f' {k}="{escape(v)}"' for k, v in (("MIDDLE_LABEL", label), ("SOURCE_LABEL", r.plug), ("TARGET_LABEL", r.socket), ("COLOR", r.color and r.color.lower())) if v) + "/>\n")
        firsts = {k.gathers[0] for k in i.children if k.gathers}
        seen = groups([(k.id, bool(k.gathers), k.id in firsts, (k.side or 1) if depth == 0 and m.two_sided else 1) for k in i.children])
        inside = "".join(pad + "  " + s for s in x)
        # Freeplane ne sait pas dire toutes les accolades emboîtées : celles-là gardent leur liste en attribut.
        inside += "".join(go(k, depth + 1, k.id in firsts, bool(k.gathers) and set(seen.get(k.id, ())) != set(k.gathers)) for k in i.children)
        return f"{pad}<node {a}>\n{inside}{pad}</node>\n" if inside else f"{pad}<node {a}/>\n"
    return '<map version="1.0.1">\n' + go(m.root, 0) + "</map>\n"

def groups(k):
    """Les idées réunies par chaque résumé, selon la règle de Freeplane : les sœurs qui précèdent, jusqu'à la marque de début ou au résumé d'avant.
    `k` : (identifiant, résumé ?, première ?, côté)."""
    if not any(x[1] for x in k): return {}
    level, out = [0] * len(k), {}
    for side in {x[3] for x in k}:
        now, item = 1, True
        for n, x in enumerate(k):
            if x[3] != side: continue
            if not x[1] or item: now, item = 0, False
            else: now += 1
            level[n] = now
    for n in range(len(k)):
        if not level[n]: continue
        got = []
        for j in range(n - 1, -1, -1):
            if k[j][3] != k[n][3]: continue
            if level[j] >= level[n]: break
            if level[j] != level[n] - 1: continue
            got += [k[j][0]] if level[j] == 0 else out.get(k[j][0], [])
            if k[j][2]: break
        out[k[n][0]] = got
    return out


def html(m):
    """Page web autonome, images comprises."""
    def br(s): return escape(s).replace("&#10;", "<br>")
    def go(i, depth):
        l, st = m.look(i, depth), ""
        if l.ink: st += f"color:{escape(l.ink)};"
        if l.fill: st += f"background:{escape(l.fill)};padding:1px 6px;border-radius:4px;"
        if l.bold: st += "font-weight:bold;"
        if l.italic: st += "font-style:italic;"
        if i.done: st += "text-decoration:line-through;opacity:.6;"
        t = br(i.text)
        if i.link.lower().startswith(("http://", "https://", "mailto:", "#")): t = f'<a href="{escape(i.link)}">{t}</a>'
        o = f'<li id="{i.id}">' + ("<small>[voilé]</small> " if i.secret else "") + ('<b class="v">●</b> ' if i.lamp else "") + "".join(f"<small>[{escape(stamps.label(n))}]</small> " for n in i.icons)
        o += "<span" + (f' style="{st}"' if st else "") + f">{t}</span>"
        if i.picture and i.picture.id in m.images:
            d = m.images[i.picture.id]
            e = pictures.ext(d)
            o += f'<br><img alt="" width="{int(i.picture.width)}" src="data:image/{"jpeg" if e == "jpg" else e};base64,{b64(d)}">'
        if i.time is not None: o += " <small>" + (f"♪ {escape(i.sound.name)} " if i.sound else "") + f"({clock(i.time)})</small>"
        if full_note(i): o += f"<p>{br(full_note(i))}</p>"
        if i.children: o += "\n<ul>\n" + "".join(go(k, depth + 1) for k in i.children) + "</ul>\n"
        return o + "</li>\n"
    return f"""<!DOCTYPE html>
<html lang="fr"><head><meta charset="utf-8"><title>{escape(m.root.text).replace("&#10;", " ")}</title>
<style>body{{background:#F1EBDF;color:#171512;font:14px/1.6 "DejaVu Sans Mono",Menlo,monospace;max-width:60em;margin:3em auto;padding:0 1em}}
ul{{list-style:none;border-left:2px solid #24211D;padding-left:1.2em;margin:.3em 0}}p{{margin:.2em 0 .6em;opacity:.75}}a{{color:#B84E06}}.v{{color:#F97316}}</style></head>
<body><ul>
{go(m.root, 0)}</ul></body></html>
"""


def _float(s):
    try: v = float(s)
    except (TypeError, ValueError): return None
    return v if abs(v) < 1e9 else None
def _color(s):
    c = css(s)
    return c.name().upper() if c else None


class _Tree:
    """Lit les `node` de Freeplane / FreeMind et les `outline` d'OPML."""
    NAMES = {"styles.important": "Important", "styles.topic": "Sujet", "styles.subtopic": "Sous-sujet", "styles.subsubtopic": "Détail"}

    def __init__(self, data, name, folder):
        self.stack, self.rich, self.buffer, self.ignored = [Idea()], None, "", {}
        self.title, self.in_title, self.folder, self.ids, self.arrows, self.images = "", False, folder, {}, [], {}
        self.styles, self.open_styles, self.used, self.depths, self.auto = [], [], set(), {}, None
        self.sums, self.firsts, self.pending = set(), set(), []
        p = expat.ParserCreate()
        p.buffer_text = True
        p.StartElementHandler, p.EndElementHandler, p.CharacterDataHandler = self.start, self.end, self.chars
        try: p.Parse(data, True)
        except expat.ExpatError as e: raise Failure(f"ligne {e.lineno}, XML mal formé") from None
        tops = self.stack[0].children
        if not tops: raise Failure()
        root = tops[0] if len(tops) == 1 else Idea(self.title or name, tops)
        for i in list(root.all()): i.children = self.braces(i.children)
        pics = self.load_pictures()
        for i in root.all():
            i.picture = pics.get(i.id)
            i.attributes = [a for a in i.attributes if not self.extra(i, a)]
            if i.link.startswith("#") and i.link[1:] in self.ids: i.link = "#" + self.ids[i.link[1:]]
            i.style = self.style_name(i.style) if any(k == i.style for k, _ in self.styles) else None
        m = MindMap(root, images=self.images, styles=[NamedStyle(self.style_name(k), l) for k, l in self.styles if ("." not in k or k in self.used) and not l.empty])
        for i in root.all():
            if all(s.name != i.style for s in m.styles): i.style = None
        self.apply_levels(m)
        for frm, to, back, both, label, color, plug, socket in self.arrows:
            to = self.ids.get(to)
            if not to: self.skip("flèches vers une idée absente"); continue
            r = Arrow(to if back else frm, frm if back else to, label, both, color)
            # « [audio] texte » : un câble de patch écrit par Ramure.
            k = next((k for k in SIGNALS if label.startswith(f"[{k}]")), None)
            if k: r.kind, r.plug, r.socket, r.label = k, plug, socket, label[len(k) + 2:].strip()
            m.arrows.append(r)
        m.prune()
        self.result = m, self.ignored

    def extra(self, i, a):
        """Vrai si l'attribut portait une donnée de Ramure, reprise."""
        n, v = a.name, a.value
        if n == "canon" and not i.canon and ".md#" in v:
            k = v.rindex(".md#")
            i.canon = Canon(v[:k] + ".md", v[k + 4:])
        elif n == "place" and not i.spot:
            q = re.fullmatch(r"(-?\d+) (-?\d+) (gauche|droite)", v)
            s = Spot(float(q[1]), float(q[2]), q[3] == "gauche") if q else None
            if not s or not s.sane: return False
            i.spot = s
        elif n == "accolade" and i.gathers:
            l = [self.ids[k] for k in v.split() if k in self.ids]
            if not l: return False
            i.gathers = l
        elif n == "voile" and v == "oui": i.secret = True
        elif n == "durée" and i.seconds is None and duration(v): i.seconds = duration(v)
        elif n == "son" and not i.sound and v.startswith("file:"):
            i.sound = None if remote(from_uri(v)) else sound.load(from_uri(v))
            return bool(i.sound)
        else: return False
        return True

    @classmethod
    def style_name(cls, k): return cls.NAMES.get(k) or k.removeprefix("styles.")

    def apply_levels(self, m):
        """Les styles par niveau de Freeplane. Les siens vont plus loin que les quatre de Ramure : le surplus est donné aux idées elles-mêmes."""
        if not self.auto or not self.depths: return
        def look(d): return self.styles[self.depths[d]][1] if d in self.depths else Look()
        deepest = max(d for _, d in m.root.walk())
        # « HEADINGS » : seules les idées qui ont des enfants sont habillées, donc rien ne vaut pour tout un niveau.
        headings = self.auto == "HEADINGS"
        shared = 0 if headings else 4 if all(look(d) == look(3) for d in range(3, deepest + 1)) else 3
        for d in range(shared):
            if not look(d).empty: m.set_level(d, look(d))
        for i, d in m.root.walk():
            if d >= shared and (not headings or i.children) and not look(d).empty: i.look = m.own(i).over(look(d))

    def braces(self, kids):
        """Retrouve les accolades d'une fratrie. Freeplane pose souvent des idées vides et invisibles pour les tenir : elles s'effacent."""
        if not any(k.id in self.sums for k in kids): return kids
        out, opened = [], set()
        for k in kids:
            side, is_sum = k.side or 1, k.id in self.sums
            if not is_sum and k.id in self.firsts and not k.text and not k.children: opened.add(side); continue
            if not is_sum and side in opened: opened.discard(side); self.firsts.add(k.id)
            if is_sum and not k.text and len(k.children) == 1:
                # Le vrai résumé est l'enfant unique du résumé vide.
                old, s, k = k.id, k.side, k.children[0]
                k.side = s
                self.sums.add(k.id)
                if old in self.firsts: self.firsts.add(k.id)
                self.ids = {n: k.id if v == old else v for n, v in self.ids.items()}
            elif is_sum and not k.text: k.text = "Résumé"
            out.append(k)
        g = groups([(k.id, k.id in self.sums, k.id in self.firsts, k.side or 1) for k in out])
        for k in out: k.gathers = g.get(k.id, [])
        return out

    def skip(self, what): self.ignored[what] = self.ignored.get(what, 0) + 1

    def look(self, a):
        # Noir sur blanc est le défaut de Freeplane, pas un choix : le papier de nuit le rendrait illisible.
        ink, fill = _color(a.get("COLOR")), _color(a.get("BACKGROUND_COLOR"))
        shape = {"fork": "bare", "bubble": "card", "rectangle": "rect", "parallelogram": "rect", "oval": "capsule", "narrow_hexagon": "hexagon", "wide_hexagon": "hexagon"}
        return Look(None if ink == "#000000" else ink, None if fill == "#FFFFFF" else fill, shape=shape.get(a.get("STYLE")))

    def dress(self, **k):
        """Modifie l'habit de l'élément ouvert : un style, sinon une idée."""
        if self.open_styles:
            t = self.open_styles[-1]
            if t is not None: self.styles[t] = (self.styles[t][0], self.styles[t][1].set(**k))
        elif len(self.stack) > 1: self.stack[-1].look = self.stack[-1].look.set(**k)

    def picture(self, uri, scale):
        if len(self.stack) > 1: self.pending.append((self.stack[-1].id, uri, scale))

    def load_pictures(self):
        out = {}
        for id, uri, scale in self.pending:
            if id in out: self.skip("images en plus sur une même idée"); continue
            if uri.lower().startswith("http"): self.skip("images en ligne"); continue
            path = from_uri(uri) if uri.startswith("file:") else unquote(uri)
            if remote(path): self.skip("images introuvables"); continue
            got = pictures.load(path if os.path.isabs(path) else os.path.join(self.folder, path)) if os.path.isabs(path) or self.folder else None
            if not got: self.skip("images introuvables"); continue
            pic, d = got
            if scale and scale > 0:
                w0, h0 = pictures.size(d)
                w = float(round(min(1200, max(24, w0 * scale))))
                pic = Picture(pic.id, w, float(max(1, round(h0 * w / w0))))
            self.images[pic.id] = d
            out[id] = pic
        return out

    def start(self, e, a):
        if self.rich is not None:
            if e == "img" and a.get("src"): self.picture(a["src"], None)
            return
        top = self.stack[-1] if len(self.stack) > 1 else None
        if e == "node":
            i = Idea(a.get("TEXT", ""), link=a.get("LINK", ""), folded=a.get("FOLDED") == "true", look=self.look(a), style=a.get("STYLE_REF") or a.get("LOCALIZED_STYLE_REF"))
            at = a.get("POSITION", "")
            i.side = -1 if at.endswith("left") else 1 if at.endswith("right") else None
            if i.style: self.used.add(i.style)
            if "ID" in a: self.ids[a["ID"]] = i.id
            if i.text.startswith("="): self.skip("formules (gardées en texte)")
            if "ENCRYPTED_CONTENT" in a: self.skip("branches chiffrées")
            if "CONTENT_ID" in a or "TREE_ID" in a: self.skip("clones")
            self.stack.append(i)
        elif e == "outline":
            self.stack.append(Idea(a.get("text", a.get("title", "")), note=a.get("_note", ""), link=a.get("url", a.get("htmlUrl", "")), done=a.get("_status") == "checked"))
        elif e == "stylenode":
            key = a.get("TEXT", a.get("LOCALIZED_TEXT", ""))
            t = None
            if key.startswith("AutomaticLayout."):
                m = re.fullmatch(r"AutomaticLayout\.level(?:\.root|,(\d+))", key)
                if m: t = self.depths[int(m[1] or 0)] = len(self.styles)
            elif key not in ("", "default", "styles.root_node", "styles.predefined", "styles.user-defined", "styles.AutomaticLayout") and not key.startswith("defaultstyle."): t = len(self.styles)
            if t is not None: self.styles.append((key, self.look(a)))
            self.open_styles.append(t)
        elif e == "font":
            k, s = {}, _float(a.get("SIZE"))
            if s and s > 0 and s != 10: k["size"] = min(48, max(8, round(s * RATIO * 2) / 2))
            if "BOLD" in a: k["bold"] = a["BOLD"] == "true"
            if "ITALIC" in a: k["italic"] = a["ITALIC"] == "true"
            self.dress(**k)
        elif e == "edge":
            if _color(a.get("COLOR")): self.dress(edge=_color(a["COLOR"]))
        elif e == "cloud" and top: top.cloud = _color(a.get("COLOR")) or "#E9B93A"
        elif e == "attribute" and top:
            if a.get("NAME", "").startswith("script"): self.skip("scripts (gardés en attributs)")
            top.attributes.append(Attribute(a.get("NAME", ""), a.get("VALUE", "")))
        elif e == "richcontent": self.rich, self.buffer = a.get("TYPE", "NODE"), ""
        elif e == "icon" and top and not self.open_styles:
            n = a.get("BUILTIN", "")
            if n in ("button_ok", "checked"): top.done = True
            elif n == "yes": top.lamp = True
            elif n: top.icons.append(n)
        elif e == "arrowlink" and top:
            s, t, c = a.get("STARTARROW", "NONE").upper() != "NONE", a.get("ENDARROW", "DEFAULT").upper() != "NONE", _color(a.get("COLOR"))
            self.arrows.append((top.id, a.get("DESTINATION", ""), s and not t, s and t, a.get("MIDDLE_LABEL") or a.get("SOURCE_LABEL") or a.get("TARGET_LABEL") or "",
                                None if c == "#000000" else c, a.get("SOURCE_LABEL"), a.get("TARGET_LABEL")))
        elif e == "hook":
            h = a.get("NAME", "")
            if h == "ExternalObject": self.picture(a.get("URI", ""), _float(a.get("SIZE")))
            elif h == "SummaryNode" and top: self.sums.add(top.id)
            elif h == "FirstGroupNode" and top: self.firsts.add(top.id)
            elif h == "FreeNode": self.skip("positions libres")
            elif h == "AutomaticLayout": self.auto = a.get("VALUE", "ALL")
            elif h in ("NodeConditionalStyles", "MapConditionalStyles"): self.skip("styles conditionnels")
            elif "TimeManagement" in h: self.skip("rappels")
            elif "latex" in h.lower(): self.skip("équations LaTeX")
        elif e == "title": self.in_title = True

    def chars(self, s):
        if self.in_title: self.title += s
        if self.rich is None: return
        # Un blanc au bord d'un morceau sépare deux mots, sauf en début de ligne.
        lead = s[0].isspace() and self.buffer and not self.buffer[-1].isspace()
        words = " ".join(s.split())
        self.buffer += (" " if lead else "") + words + (" " if words and s[-1].isspace() else "")

    def end(self, e):
        if self.rich is not None:
            if e in ("p", "br", "li", "div", "tr", "h1", "h2", "h3"): self.buffer = self.buffer.rstrip(" ") + "\n"
            if e != "richcontent": return
            kind, self.rich, t = self.rich, None, self.buffer.strip()
            if len(self.stack) < 2 or not t or self.open_styles: return
            i = self.stack[-1]
            if kind == "NODE": i.text = t
            elif kind == "DETAILS": i.detail = t
            else: i.note += ("\n\n" if i.note else "") + t
            return
        if e == "title": self.in_title = False
        if e == "stylenode" and self.open_styles: self.open_styles.pop()
        if e in ("node", "outline") and len(self.stack) > 1:
            i = self.stack.pop()
            self.stack[-1].children.append(i)
