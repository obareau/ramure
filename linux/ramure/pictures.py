"""Prépare une image pour la carte : réduite si elle est immense, rangée sous l'empreinte de son contenu."""
import hashlib
import os
from functools import lru_cache

from PyQt6.QtCore import QBuffer, QByteArray, QIODevice, QSize, Qt
from PyQt6.QtGui import QImage, QImageReader

from .model import Picture

MAX, BIG = 1600, 100_000_000
_cache = {}


def _reader(data):
    b = QBuffer()
    b.setData(QByteArray(data))
    b.open(QIODevice.OpenModeFlag.ReadOnly)
    r = QImageReader(b)
    r.keep = b
    r.setAutoTransform(True)
    return r

def encode(img, fmt="PNG", quality=-1):
    b = QBuffer()
    b.open(QIODevice.OpenModeFlag.WriteOnly)
    return bytes(b.data()) if img.save(b, fmt, quality) else None

def size(data):
    s = _reader(data).size()
    return (s.width(), s.height()) if s.isValid() else (0, 0)

def prepare(data):
    """(image, données), ou None si ce n'en est pas une."""
    if len(data) >= BIG: return None
    r = _reader(data)
    s, kind = r.size(), bytes(r.format()).decode()
    if not r.canRead(): return None
    w, h, turned = s.width(), s.height(), r.transformation() != r.transformation().TransformationNone
    if not s.isValid() or max(w, h) > MAX or turned or kind not in ("png", "jpeg", "jpg", "gif"):
        # Réduite pendant la lecture : une photo géante ne passe pas en entier par la mémoire.
        if s.isValid() and max(w, h) > MAX: r.setScaledSize(s.scaled(QSize(MAX, MAX), Qt.AspectRatioMode.KeepAspectRatio))
        i = r.read()
        if i.isNull(): return None
        if max(i.width(), i.height()) > MAX: i = i.scaled(MAX, MAX, Qt.AspectRatioMode.KeepAspectRatio, Qt.TransformationMode.SmoothTransformation)
        data = encode(i) if i.hasAlphaChannel() else encode(i, "JPEG", 85)
        w, h = i.width(), i.height()
    elif r.read().isNull(): return None
    k = min(1, 220 / w, 260 / h)
    return Picture(hashlib.sha256(data).hexdigest()[:24], float(round(w * k)), float(max(1, round(h * k)))), data

def load(path):
    try:
        if not os.path.isfile(path) or os.path.getsize(path) >= BIG: return None
        with open(path, "rb") as f: return prepare(f.read())
    except OSError: return None

def image(id, images, wide=None):
    """L'image, dans la plus petite version qui couvre `wide` pixels."""
    if id not in images: return None
    l = _cache.get(id)
    if l is None:
        if len(_cache) > 200: _cache.clear()
        i = _reader(images[id]).read()
        l = _cache[id] = [i.convertToFormat(QImage.Format.Format_ARGB32_Premultiplied) if not i.isNull() else i]
    if l[0].isNull(): return None
    k = 0
    while wide and l[k].width() >= wide * 2 and min(l[k].width(), l[k].height()) > 3:
        if k + 1 == len(l): l.append(l[k].scaled(l[k].width() // 2, max(1, l[k].height() // 2), Qt.AspectRatioMode.IgnoreAspectRatio, Qt.TransformationMode.SmoothTransformation))
        k += 1
    return l[k]

def ext(d): return "jpg" if d[:2] == b"\xff\xd8" else "gif" if d[:2] == b"GI" else "png"
