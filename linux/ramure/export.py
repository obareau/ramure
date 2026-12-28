"""Écrire une carte dans tous les formats, depuis la fenêtre ou la ligne de commande."""
import os

from . import formats, pictures
from .grow import write_gif
from .model import Failure
from .models import write_file
from .render import Renderer
from .sound import waves

KINDS = [("pdf", "PDF"), ("png", "Image PNG"), ("gif", "Carte qui pousse, GIF animé"), ("html", "Page web"), ("md", "Markdown"), ("txt", "Texte indenté"), ("mm", "Freeplane"), ("opml", "OPML")]


def write(m, ext, night, path):
    if ext == "gif": write_gif(m, night, path); return
    if ext == "mm" and m.images:
        # Freeplane garde les images à part : un dossier voisin les reçoit.
        name = os.path.splitext(os.path.basename(path))[0] + "_images"
        d = os.path.join(os.path.dirname(os.path.abspath(path)), name)
        os.makedirs(d, exist_ok=True)
        for id, data in m.images.items(): write_file(os.path.join(d, f"{id}.{pictures.ext(data)}"), data)
        write_file(path, formats.freeplane(m, name).encode())
        return
    make = {"pdf": lambda: Renderer.of(m, night).pdf(), "png": lambda: Renderer.of(m, night).png(), "html": lambda: formats.html(m), "md": lambda: formats.markdown(m.root),
            "txt": lambda: formats.plain(m.root), "mm": lambda: formats.freeplane(m), "opml": lambda: formats.opml(m.root), "ramure": lambda: waves.filled(m).dump()}.get(ext)
    if not make: raise Failure(f"Ramure ne sait pas écrire « .{ext} »")
    d = make()
    if not d: raise Failure("l'export est vide")
    write_file(path, d.encode() if isinstance(d, str) else d)
