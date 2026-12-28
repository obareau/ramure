"""Les modules, leurs prises et leurs câbles."""
import re
from collections import namedtuple

from .model import SIGNALS, Arrow, Attribute, flat, fold

CSS = {"audio": "#D64533", "cv": "#3B6EA8", "gate": "#E9B93A", "midi": "#5E8C4A"}
Jack = namedtuple("Jack", "name out")
GATE = {"gate", "trig", "trigger", "clock", "clk", "sync", "reset", "run", "accent"}
CV = {"cv", "oct", "voct", "pitch", "env", "lfo", "mod", "fm", "pwm", "cutoff", "freq", "velocity", "sh"}
MODULES = [("VCO", "1V/OCT, FM, SYNC", "SAW, PULSE, TRI"), ("VCF", "IN, CUTOFF CV", "OUT"), ("VCA", "IN, CV", "OUT"), ("Enveloppe", "GATE", "ENV"),
           ("LFO", "RESET", "LFO SIN, LFO SQR"), ("Bruit", "", "NOISE"), ("Séquenceur", "CLOCK, RESET", "PITCH, GATE"), ("Clavier", "MIDI IN", "MIDI OUT, PITCH, GATE"),
           ("Mélangeur", "1, 2, 3, 4", "MIX"), ("Effet", "IN L, IN R", "OUT L, OUT R"), ("Sortie", "L, R", "")]


def guess(*names):
    """Le signal, deviné d'après le nom des prises."""
    w = {p for n in names if n for p in re.split(r"[\W_]+", fold(n)) if p}
    return "midi" if "midi" in w else "gate" if w & GATE else "cv" if w & CV else "audio"

def side(a):
    n = fold(a.name)
    return False if n in ("entrees", "in", "ins", "inputs") else True if n in ("sorties", "out", "outs", "outputs") else None

def names(s): return [n.strip() for n in s.split(",") if n.strip()]
def jacks(i): return list(dict.fromkeys(Jack(n, side(a)) for a in i.attributes if side(a) is not None for n in names(a.value)))

def set_jacks(i, ins, outs):
    """Remplace les prises d'une idée, sans toucher à ses autres attributs."""
    i.attributes = [a for a in i.attributes if side(a) is None] + [Attribute(n, ", ".join(names(v))) for n, v in (("Entrées", ins), ("Sorties", outs)) if names(v)]

def cable(m, a, ja, b, jb, kind):
    """Un câble de `a` vers `b`, remis dans le sens sortie → entrée, ou le texte du refus."""
    if (ja and not ja.out) or (not ja and jb and jb.out): a, ja, b, jb = b, jb, a, ja
    if ja and not ja.out: return "Deux entrées ne se branchent pas ensemble"
    if jb and jb.out: return "Deux sorties ne se branchent pas ensemble"
    if a == b and not (ja and jb): return ""
    if jb and any(x.kind and x.to == b and x.socket == jb.name for x in m.arrows): return f"« {jb.name} » est déjà branchée"
    c = Arrow(a, b, kind=kind or guess(ja and ja.name, jb and jb.name), plug=ja and ja.name, socket=jb and jb.name)
    if any(x.kind and (x.frm, x.to, x.plug, x.socket) == (a, b, c.plug, c.socket) for x in m.arrows): return ""
    return c

def sheet(m):
    """Feuille de patch : un câble par ligne, rangés par signal."""
    def end(id, jack):
        i = m.find(id)
        return ((flat(i.text) or "Idée") if i else "?") + (f" · {jack}" if jack else "")
    out = []
    for k in SIGNALS:
        l = [a for a in m.arrows if a.kind == k]
        if not l: continue
        w = max(len(end(a.frm, a.plug)) for a in l)
        out.append("\n".join([k.upper()] + [f"  {end(a.frm, a.plug):<{w}}  →  {end(a.to, a.socket)}" + (f"   ({a.label})" if a.label else "") for a in l]))
    return "\n\n".join(out)
