"""Contrôles automatiques : ramure --selftest. Rien n'est écrit hors d'un dossier temporaire."""
import math
import os
import random
import struct
import tempfile
import time
import traceback
import wave
from pathlib import Path

from PyQt6.QtCore import QByteArray, QEvent, QMimeData, QPoint, QPointF as P, QRectF as R, Qt
from PyQt6.QtGui import QFontInfo, QImage, QImageReader, QMouseEvent
from PyQt6.QtTest import QTest
from PyQt6.QtWidgets import QApplication

from . import dialogs, export, formats, models, patch, pictures, render, rundown, sound, stamps
from .app import Ramure, dress
from .canon import Library
from .canvas import Field
from .dice import Combat, Dice, Gauge, Throw
from .editor import Editor
from .flash import Flash, Pen
from .grow import Sprout
from .layout import Drop, Layout
from .model import Arrow, Attribute, Canon, Clip, Failure, Idea, Look, MindMap, NamedStyle, Sound
from .prefs import prefs
from .story import Story, Teller
from .system import WINDOWS, file_name, from_uri, remote, to_uri
from .theme import mono
from .tour import tour
from .window import matcher

K, B = Qt.Key, Qt.MouseButton
NO, CTRL, SHIFT, ALT = Qt.KeyboardModifier.NoModifier, Qt.KeyboardModifier.ControlModifier, Qt.KeyboardModifier.ShiftModifier, Qt.KeyboardModifier.AltModifier


def I(t, *kids, **k): return Idea(t, [x if isinstance(x, Idea) else Idea(x) for x in kids], **k)
def shape(i): return f"{i.text}|{i.note}|{i.link}|{i.done}|{i.lamp}(" + ",".join(map(shape, i.children)) + ")"
def overlaps(l):
    n = l.nodes
    return sum(n[a].frame.intersects(n[b].frame) for a in range(len(n)) for b in range(a))
def named(m, t): return next(i for i in m.root.all() if i.text == t)
def id_(m, t): return named(m, t).id
def lay(m): return Layout(m, render.size)
def back(m, ext):
    d = {"mm": formats.freeplane(m), "opml": formats.opml(m.root), "md": formats.markdown(m.root)}[ext]
    return formats.read(d.encode(), ext, "x")[0]
def fails(f, *a):
    try: f(*a)
    except Failure: return True
    return False


class Checks:
    def __init__(self, qt, tmp): self.qt, self.tmp, self.bad, self.n = qt, Path(tmp), 0, 0
    def ok(self, v, what):
        self.n += 1
        if not v: self.bad += 1
        print(("✓ " if v else "✗ ") + what)

    def test_layout(self):
        m, rnd = tour(), random.Random(7)
        l = lay(m)
        self.ok(len(l.nodes) == m.root.count and not overlaps(l), "disposition : tout est posé, rien ne se chevauche")
        self.ok({k.side for k in m.root.children} == {1, -1}, "disposition : branches des deux côtés")
        one = m.copy()
        one.two_sided = False
        self.ok(all(n.side == 1 for n in lay(one).nodes), "disposition : tout à droite")
        good, count = True, m.root.count
        for _ in range(400):
            ids = [i.id for i in m.root.all()]
            a, b = rnd.choice(ids), rnd.choice(ids)
            m.move(a, b, None, rnd.choice((1, -1, None)))
            good &= m.root.count == count and not overlaps(lay(m))
        self.ok(good, "déplacements : 400 au hasard, aucune idée perdue, aucun chevauchement")
        t = tour()
        w = t.root.children[0]
        self.ok(not t.move(w.id, w.children[0].id) and not t.move(t.root.id, w.id), "déplacements : jamais une branche dans elle-même")
        l = lay(t)
        a, b = l.get(w.children[0].id).frame, l.get(w.children[1].id).frame
        self.ok(l.drop(P(a.center().x(), (a.bottom() + b.top()) / 2), set(), True) == Drop(w.id, w.children[1].id, 1), "glisser : entre deux sœurs, on s'insère entre les deux")
        self.ok(l.drop(P(9000, 9000), set(), True) is None, "glisser : loin de tout, rien ne bouge")
        self.ok(l.get(l.neighbour(t.root.id, "left")).side == -1 and l.neighbour(w.id, "left") == t.root.id, "flèches : gauche et droite suivent la carte")
        big = MindMap(Idea("x", [I(f"b{n}", *(I(f"c{n}.{k}", *(f"d{j}" for j in range(5))) for k in range(10))) for n in range(20)]))
        lay(big)
        s = time.perf_counter()
        n = len(lay(big).nodes)
        ms = (time.perf_counter() - s) * 1000
        self.ok(ms < 150, f"{n} idées disposées en {ms:.1f} ms")

    def rich(self):
        img = QImage(440, 294, QImage.Format.Format_RGB32)
        img.fill(0x3366AA)
        pic, data = pictures.prepare(pictures.encode(img))
        a2 = I("a2", note="long\ntexte", detail="petit", icons=["idea", "full-1", "50%"], attributes=[Attribute("PV", "7/10")])
        a = I("a", I("a1", picture=pic), a2, look=Look(ink="#D64533", edge="#5E8C4A", shape="capsule", bold=True, size=19.5), cloud="#E9B93A")
        b = I("b", I("b1", link="https://exemple.fr/?a=1&b=2", done=True), lamp=True, style="Important")
        m = MindMap(I("C", a, b), [Arrow(a.children[0].id, b.children[0].id, "va vers", color="#7A5AA0"), Arrow(a2.id, b.id, both=True)], {pic.id: data}, [NamedStyle("Important", Look(ink="#3B6EA8", bold=True))])
        return m, pic

    def test_formats(self):
        m, pic = self.rich()
        self.ok(pic.width == 220 and pic.height == 147 and pictures.prepare(b"non") is None, "image : réduite à l'affichage, un faux fichier est refusé")
        self.ok(MindMap.load(m.dump()) == m, ".ramure : aller-retour identique")
        self.ok(MindMap.load(b'{"root":{"text":"x","children":[{"text":"y"}]}}').root.children[0].side == 1, ".ramure : champs absents tolérés")
        self.ok(fails(MindMap.load, b'{"version":99,"root":{"text":"x"}}') and fails(MindMap.load, b"{"), ".ramure : abîmé ou plus récent que l'app, refusé")
        t = tour()
        self.ok(shape(back(t, "mm").root) == shape(t.root) and [k.side for k in back(t, "mm").root.children] == [k.side for k in t.root.children], "Freeplane : aller-retour sans perte")
        for i in t.root.all(): i.lamp = False
        self.ok(shape(back(t, "opml").root) == shape(t.root), "OPML : aller-retour sans perte")
        md = MindMap(I("C", I("A", I("un", "deux", done=True), note="une note"), "B"))
        self.ok(shape(back(md, "md").root) == shape(md.root), "Markdown : aller-retour")
        self.ok([shape(i) for i in formats.outline("a\n\tb\n\t\tc\n\td\ne")] == [shape(I("a", I("b", "c"), "d")), shape(I("e"))], "texte indenté : les niveaux deviennent des branches")
        self.ok(fails(formats.read, b"<map><node", "mm", "x"), "fichier abîmé : refusé, pas de carte à moitié lue")
        f = self.tmp / "riche.mm"
        export.write(m, "mm", False, str(f))
        n, lost = formats.read(f.read_bytes(), "mm", "riche", str(self.tmp))
        a, b = n.root.children
        self.ok(a.look == m.root.children[0].look and a.cloud == "#E9B93A" and a.children[1].icons == ["idea", "full-1", "50%"] and a.children[1].attributes == [Attribute("PV", "7/10")] and a.children[1].detail == "petit", "Freeplane : habits, tampons, nuages, attributs reviennent")
        self.ok(a.children[0].picture == pic and len(n.images) == 1 and n.look(b, 1).ink == "#3B6EA8", "Freeplane : image et couleur de style reviennent")
        self.ok([(x.label, x.both) for x in n.arrows] == [("va vers", False), ("", True)] and n.arrows[0].color == "#7A5AA0" and n.arrows[0].to == b.children[0].id, "Freeplane : flèches comprises")
        self.ok(not lost, "Freeplane : rien de laissé de côté à l'aller-retour")
        page = formats.html(m)
        self.ok("data:image/png;base64," in page and "<script>" not in formats.html(MindMap(Idea("<script>"))), "page web : images incluses, texte échappé")
        for ext in ("pdf", "png", "html", "md", "txt", "opml", "ramure"): export.write(m, ext, False, str(self.tmp / ("x." + ext)))
        self.ok((self.tmp / "x.pdf").read_bytes()[:5] == b"%PDF-" and QImage(str(self.tmp / "x.png")).width() > 400 and MindMap.load((self.tmp / "x.ramure").read_bytes()) == m, "export : tous les formats s'écrivent")
        c = m.clip([m.root.children[0], m.root.children[1]]).fresh()
        ids, old = {i.id for k in c.ideas for i in k.all()}, {i.id for i in m.root.all()}
        self.ok(not ids & old and len(c.arrows) == 2 and all(x.frm in ids and x.to in ids for x in c.arrows) and Clip.load(c.dump()).ideas == c.ideas, "copie : identifiants neufs, flèches comprises")
        x = m.copy()
        x.root.remove(x.root.children[0].children[0].id)
        x.prune()
        self.ok(len(x.arrows) == 1 and not x.images, "flèches et images : elles partent avec leur idée")
        self.ok(m.look(m.root.children[1], 1) == Look(ink="#3B6EA8", bold=True) and lay(m).get(id_(m, "a1")).edge == "#5E8C4A" and not lay(m).get(id_(m, "b1")).edge, "style et câble : la couleur descend dans la branche, pas chez les voisines")
        q = QImage(64, 64, QImage.Format.Format_ARGB32)
        from PyQt6.QtGui import QPainter
        good = True
        for s in stamps.KNOWN:
            q.fill(0)
            p = QPainter(q)
            stamps.draw(p, s, R(0, 0, 64, 64), render.CREAM)
            p.end()
            good &= any(q.pixelColor(x, y).alpha() for x in range(0, 64, 3) for y in range(0, 64, 3))
        self.ok(good, "tampons : tous se dessinent")

    def test_search(self):
        m, _ = self.rich()
        self.ok(m.root.filtered({id_(m, "a2")}).count == 3, "filtre : les résultats et leurs parents")
        self.ok(matcher("TEXTE #note")(named(m, "a2")) and not matcher("texte #fait")(named(m, "a2")) and matcher("#image")(named(m, "a1")) and matcher("#important")(named(m, "b")), "recherche : texte et critères se combinent")

    def test_levels(self):
        m = MindMap(I("C", I("a", I("a1", I("a2", "a4")), look=Look(ink="#111111")), I("b", "b1", style="S")), styles=[NamedStyle("S", Look(ink="#FF0000", fill="#00FF00"))])
        m.set_level(1, Look(fill="#0000FF", size=23.0))
        m.set_level(3, Look(italic=True))
        def look(m, t): return m.look(named(m, t), len(m.root.path(id_(m, t))) - 1)
        self.ok(look(m, "a") == Look(ink="#111111", fill="#0000FF", size=23) and look(m, "b") == Look(ink="#FF0000", fill="#00FF00", size=23), "niveau : l'idée passe avant son style, son style avant le niveau")
        self.ok(look(m, "a1").empty and look(m, "a2").italic and look(m, "a4").italic, "niveau : les détails valent pour tout ce qui est plus profond")
        self.ok(MindMap.load(m.dump()) == m and not overlaps(lay(m)), "niveau : gardé dans .ramure, la place suit la taille des lettres")
        n = back(m, "mm")
        self.ok(all(look(n, t) == look(m, t) for t in ("a", "b", "a1", "a4")), "niveau : même allure après un aller-retour .mm")

    def test_braces(self):
        def make(): return MindMap(I("C", I("p", *"abcde"), I("q", "r")))
        def add(m, t, on):
            g = m.gatherable([id_(m, x) for x in on])
            if g: m.insert(Idea(t, gathers=g[1]), g[0].id, None, m.find(g[1][-1]).side); m.tidy()
            return bool(g)
        def order(m, p): return "".join(k.text for k in named(m, p).children)
        def names(m, s): return "".join(m.find(g).text for g in named(m, s).gathers)
        m = make()
        self.ok(add(m, "S", "ca") and names(m, "S") == "abc" and order(m, "p") == "abcSde", "accolade : réunit la suite entière, résumé rangé derrière")
        self.ok(not m.gatherable([id_(m, "c"), id_(m, "d")]) and not m.gatherable([id_(m, "a"), id_(m, "q")]) and not m.gatherable([id_(m, "S")]), "accolade : refuse d'en couper une autre, de mêler deux parents, de se doubler")
        self.ok(add(m, "T", "Sd") and names(m, "T") == "abcd" and not overlaps(lay(m)), "accolade : peut en contenir une autre")
        self.ok(len(render.Renderer.of(m).hooks()) == 2, "accolade : dessinée")
        self.ok(MindMap.load(m.dump()) == m and names(back(m, "mm"), "S") == "abc", "accolade : gardée dans .ramure et .mm")
        x = make()
        add(x, "S", "bc")
        x.shift(id_(x, "c"), 1)
        self.ok(names(x, "S") == "b" and order(x, "p") == "abSdce", "accolade : descendre par-dessus une idée du dehors fait sortir")
        rnd, x, good = random.Random(3), make(), True
        add(x, "S", "bc")
        count = x.root.count
        for _ in range(600):
            ids = [i.id for i in x.root.all()]
            a = rnd.choice(ids)
            r = rnd.randrange(4)
            if r == 0: x.shift(a, rnd.choice((1, -1)))
            elif r == 1: x.move_all([i.id for i in x.tops(rnd.sample(ids, 2))], rnd.choice(ids))
            elif r == 2:
                g = x.gatherable(rnd.sample(ids, 2))
                if g and count < 40: x.insert(Idea("s", gathers=g[1]), g[0].id, None, x.find(g[1][-1]).side); x.tidy(); count += 1
            else: x.promote(a) if rnd.random() < 0.5 else x.demote(a)
            good &= x.root.count == count and len({i.id for i in x.root.all()}) == count and not overlaps(lay(x)) and MindMap.load(x.dump()) == x
        self.ok(good, "accolade : 600 opérations au hasard, rien de perdu, rien ne se chevauche, .ramure fidèle")

    def test_dice(self):
        want = {"2d6+3": Dice(2, 6, 3), "un D20 ici": Dice(1, 20), "d%": Dice(1, 100), "3d8 − 1": Dice(3, 8, -1), "cd5": None, "d1": None, "Id6x": None}
        self.ok(all(Dice.find(k) == v for k, v in want.items()), "dé : lu dans un texte, refusé si douteux")
        r = [Dice(2, 6).roll() for _ in range(2000)]
        self.ok({x for a in r for x in a} == set(range(1, 7)), "dé : toutes les faces sortent, aucune autre")
        t = [Throw.free(Dice(1, 20, 2), 1).total for _ in range(4000)]
        self.ok(abs(sum(t) / 4000 - 15.825) < 0.5, "dé : l'avantage garde le plus haut")
        table = I("Rencontre 2d6", "2-6 : a", "7 : b", "8-12 : c")
        self.ok(Throw.ranges(table.children) == [(2, 6), (7, 7), (8, 12)] and Throw.ranges([I("1 : a"), I("3 : b")]) is None and Throw.ranges([I("01-50 a"), I("51-00 b")]) == [(1, 50), (51, 100)], "table : tranches lues, trous refusés, 00 vaut 100")
        hit = [Throw.of(table).target for _ in range(6000)]
        self.ok(abs(hit.count(table.children[0].id) / 6000 - 15 / 36) < 0.04, "table : les chances sont celles du dé écrit")
        table.children[0].done = True
        self.ok(all(Throw.of(table).target != table.children[0].id for _ in range(300)), "table : une ligne déjà sortie ne revient pas")
        for k in table.children: k.done = True
        self.ok(Throw.of(table) is None, "table : tout est sorti, rien n'est tiré")
        two = [I("x"), I("y")]
        n = sum(Throw.flip(two).target == two[0].id for _ in range(4000))
        self.ok(abs(n - 2000) < 220 and Throw.of(I("choix", *two)).coin and not Throw.of(I("choix", *two, "z")).coin, "pièce : équitable, et seulement entre deux branches")
        g = Gauge.read("7/10")
        self.ok([g.told(x) for x in ("-5", "−9", "+9", "4", "", "-")] == ["2/10", "0/10", "10/10", "4/10", None, None] and not Gauge.read("24/12/2026") and not Gauge.read("7/6"), "jauge : retirer, rendre, fixer ; une date n'en est pas une")
        a, b, c = (I(x, attributes=[Attribute("Init", i), Attribute("*PV", v)]) for x, i, v in (("a", "+90", "5/5"), ("b", "+50", "0/5"), ("c", "+10", "5/5")))
        f = Combat()
        f.enter([c, a, b])
        up = lambda i: not Combat.down(next(x for x in (a, b, c) if x.id == i))  # noqa: E731
        self.ok([x.id for x in f.order] == [a.id, b.id, c.id] and Combat.life(a) == 1, "combat : rangé par initiative, bonus compris")
        self.ok(f.next(up) and f.now == c.id and f.next(up) and f.now == a.id and f.round == 2, "combat : un combattant à terre est sauté, le tour avance")
        f.set(a.id, -5)
        self.ok(f.now == a.id and f.order[-1].id == a.id, "combat : changer un score ne vole le tour de personne")
        f.keep(lambda i: i != a.id)
        self.ok(f.now == b.id and not f.next(lambda _: False), "combat : une idée supprimée en sort ; personne debout, on s'arrête")

    def test_veil(self):
        trap = I("SECRET piège", I("SECRET fosse"), secret=True)
        room = I("Coffre", trap, attributes=[Attribute("*PV", "3/3"), Attribute("PV", "1/2")], note="SECRET note")
        m = MindMap(I("C", room, I("porte", link="#" + trap.id)))
        p = m.for_players()
        texts = [formats.html(p), formats.markdown(p.root), formats.plain(p.root), formats.opml(p.root), formats.freeplane(p), p.dump().decode()]
        self.ok(m.secrets == 2 and all("SECRET" not in t and trap.id not in t and "Coffre" in t for t in texts), "voile : aucun secret dans les six formats de la version joueurs")
        self.ok([a.name for a in p.root.children[0].attributes] == ["PV"], "voile : un attribut à étoile reste chez le MJ")
        self.ok(back(m, "mm").secrets == 2 and MindMap.load(m.dump()).secrets == 2, "voile : gardé dans .ramure et .mm")
        self.ok(sum(s.veiled for s in rundown.Rundown(m.root, False).steps) == 2, "voile : signalé dans le conducteur")
        n = MindMap(I("C", I("a", I("b", "c"), "d", secret=True)))
        n.unveil(id_(n, "b"))
        self.ok(not n.veiled(id_(n, "c")) and n.veiled(id_(n, "d")), "voile : dévoiler une idée enfouie laisse ses voisines cachées")

    def test_time(self):
        good = {"3": 180, "3:20": 200, "90s": 90, "2m30": 150, "1h15": 4500, "1:02:03": 3723, "x": None, "3:75": None, "": None}
        self.ok(all(rundown.parse(k) == v for k, v in good.items()) and all(rundown.parse(rundown.clock(v)) == v for v in (59, 200, 3723, 36000)), "durées : lues, refusées si douteuses, relues telles qu'affichées")
        root = I("émission", I("intro", seconds=60.0, side=1), I("interview", "q1", I("q2"), seconds=600.0, side=1), I("morceau", sound=Sound("/x.wav", "x.wav", 32.0), side=1), I("gauche", side=-1))
        root.children[1].children[0].seconds = 120.0
        r = rundown.Rundown(root, True)
        self.ok([s.idea.text for s in r.steps] == ["émission", "intro", "interview", "q1", "q2", "morceau", "gauche"], "conducteur : le côté droit d'abord, de haut en bas")
        s = r.steps
        self.ok(r.total == 692 and (s[2].start, s[2].end, s[4].start, s[4].end) == (60, 660, 180, 660), "conducteur : la durée d'un parent vaut pour sa branche")
        self.ok((r.late(1, 30), r.late(1, 75), r.late(4, 100), r.late(4, 400), r.left(5, 0)) == (0, 15, -80, 0, 32), "conducteur : retard, avance et reste")
        w = rundown.Stopwatch()
        for t in (0, 10, 50): w.toggle(t)
        self.ok(w.read(55) == 15 and w.running, "chronomètre : les pauses ne comptent pas")

    def test_sound(self):
        f = self.tmp / "essai.wav"
        with wave.open(str(f), "wb") as w:
            w.setnchannels(1); w.setsampwidth(2); w.setframerate(22050)
            w.writeframes(b"".join(struct.pack("<h", 0 if n < 22050 else int(20000 * math.sin(n / 8))) for n in range(44100)))
        s, v = sound.load(str(f)), sound.measure(str(f))
        self.ok(bool(s) and abs(s.seconds - 2) < 0.11 and bool(v) and len(v) == 160 and v[20] < 10 and v[120] > 200, "son : durée juste, l'onde montre le silence puis le son")
        (self.tmp / "faux.mp3").write_bytes(b"non")
        self.ok(sound.load(str(self.tmp / "faux.mp3")) is None, "son : un faux fichier est refusé")
        lost = Sound("/nulle/part/essai.wav", "essai.wav", 2.0)
        self.ok(sound.find(lost, None) is None and sound.find(lost, str(self.tmp)), "son : retrouvé à côté de la carte, sinon déclaré perdu")

    def test_canon(self):
        d = self.tmp / "canon"
        (d / "gens").mkdir(parents=True)
        (d / "_gabarits").mkdir()
        card = "---\nname: Zoé-7\ntype: personnage\nstatut: canonique\naliases: [\"Zoé, la muette\", Z7]\nrace: robotarii\ndate: 2026-01-01\n---\n# Zoé\nElle se tait.\n"
        (d / "gens/zoe-7.md").write_text(card, "utf-8")
        (d / "gens/pol.md").write_text("---\nstatut: stub\n---\nPol\n", "utf-8")
        (d / "_gabarits/x.md").write_text("x", "utf-8")
        (d / "index.md").write_text("x", "utf-8")
        l = Library.scan(str(d))
        c, p = l.named("ZOE 7"), l.named("pol")
        self.ok(len(l.cards) == 2 and c and c.names == ["Zoé-7", "zoe-7", "Zoé, la muette", "Z7"], "canon : en-têtes lus, gabarits et index laissés de côté")
        i = I("Zoé", canon=c.link, attributes=[Attribute("race", "Robotarii")])
        self.ok(l.state(i).kind == "ok" and l.state(I("x")) is None and l.state(I("pol", canon=p.link)).kind == "draft", "canon : conforme même écrit autrement, statut signalé")
        i.attributes = [Attribute("race", "humaine")]
        self.ok(l.state(i).kind == "clash" and "robotarii" in l.state(i).what[0], "canon : un attribut qui contredit la fiche est nommé")
        i.attributes = []
        (d / "gens/zoe-7.md").write_text(card.replace("2026-01-01", "2026-02-02"), "utf-8")
        self.ok(Library.scan(str(d)).state(i).kind == "ok", "canon : la date de révision seule ne compte pas")
        (d / "gens/zoe-7.md").write_text(card.replace("se tait", "parle"), "utf-8")
        n = Library.scan(str(d), l)
        self.ok(n.state(i).kind == "changed" and Library.difference(i.canon, n.card(i.canon)) == [(True, "Elle se tait."), (False, "Elle parle.")], "canon : une fiche modifiée se voit, ligne à ligne")
        (d / "gens/zoe-7.md").unlink()
        self.ok(Library.scan(str(d)).state(i).kind == "missing" and Library.scan(str(d / "absent")) is None, "canon : fiche supprimée signalée, dossier absent sans fausse alerte")
        m = MindMap(I("C", i))
        self.ok(MindMap.load(m.dump()) == m and isinstance(back(m, "mm").root.children[0].canon, Canon) and not m.for_players().root.children[0].canon, "canon : gardé dans .ramure et .mm, caché aux joueurs")

    def test_story(self):
        m = MindMap(I("C", I("A", "a1", "a2"), I("B", "b1"), I("F", "f1", folded=True), I("V", secret=True), "Z"), two_sided=False)
        s = Story(m)
        self.ok([s.text(k) for k in range(len(s.stops))] == ["C", "A", "a1", "a2", "B", "b1", "F", "Z", "La carte entière"], "récit : dans l'ordre de lecture, sans le voilé ni le replié")
        self.ok([s.next_branch(k) for k in (0, 2, 7, 8)] == [1, 4, 8, 8] and [s.previous_branch(k) for k in (3, 4, 1, 8, 0)] == [1, 1, 0, 7, 0], "récit : branche suivante, branche précédente")
        a, b = s.view(2, 1000, 650), s.view(8, 1000, 650)
        self.ok(a.scale > 2 and Story.between(a, b, 0, 1000, 650) == a and Story.between(a, b, 1, 1000, 650) == b, "récit : l'idée en grand, le trajet part et arrive juste")
        t = Teller(s)
        t.resize(1000, 650)
        t.go(4); t.step(0.3)
        mid = t.now
        t.go(1)
        self.ok(abs(t.now.x - mid.x) < 0.01 and abs(t.now.scale - mid.scale) < 0.01, "récit : un appui en route ne fait pas sauter la vue")
        QTest.keyClick(t, K.Key_End)
        t.step(5)
        self.ok(t.at == s.last and t.now == s.view(s.last, 1000, 650) and not t.grab().isNull(), "récit : la fin montre toute la carte")
        t.close()

    def test_models(self):
        for x in models.built_in(): self.ok(not overlaps(lay(x.map)), f"modèle « {x.name} » : rien ne se chevauche")
        m = MindMap(I("C", I("a", done=True), I("b", "c")), two_sided=False)
        m.arrows, m.root.children[0].link = [Arrow(id_(m, "a"), id_(m, "b"))], "#" + id_(m, "b")
        n = m.renewed()
        self.ok(not {i.id for i in n.root.all()} & {i.id for i in m.root.all()} and n.arrows[0].frm == id_(n, "a") and named(n, "a").link == "#" + id_(n, "b") and not named(n, "a").done and not n.two_sided, "modèle : la carte neuve ne partage rien avec lui, flèches et liens suivent")
        self.ok(models.clean(" ../a:b/c\n ") == "-a-b-c" and models.clean(" .. ") is None and models.clean("Été n°2") == "Été n°2", "modèle : nom de fichier sans piège")
        empty = models.own() == []
        models.save(m, "Zèbre")
        models.save(m, "Âne")
        (models.folder() / "cassé.ramure").write_text("{", "utf-8")
        self.ok(empty and [x.name for x in models.own()] == ["Âne", "Zèbre"] and models.own()[0].map == m, "modèle : rangés, relus, un fichier abîmé ne gêne pas")
        got = []
        s = models.Shelf(got.append)
        s.fill()
        s.choose(s.slots[0])
        for k in (K.Key_Right, K.Key_Down, K.Key_Return): QTest.keyClick(s, k)
        self.ok(got and got[0].root.text == models.built_in()[3].map.root.text, "étagère : flèches et Retour")

    def test_grow(self):
        m, _ = self.rich()
        r = render.Renderer.of(m)
        s, l = Sprout(r, m.arrows), r.layout
        self.ok(all((n.parent is None) == (s.at(0).fades.get(n.id, 1) != 0) for n in l.nodes), "carte qui pousse : au début, le centre seul")
        late = s.at(s.end)
        self.ok(not late.fades and all(late.frames[n.id] == n.frame for n in l.nodes) and len(late.arrows) == 2, "carte qui pousse : à la fin, chaque idée est à sa place")
        f = self.tmp / "x.gif"
        export.write(m, "gif", False, str(f))
        q = QImageReader(str(f))
        n, last, wait = q.imageCount(), None, 0
        while q.canRead():
            i = q.read()
            if i.isNull(): break
            last, wait = i, q.nextImageDelay()
        full = r.image(last.width() / r.area.width()) if last else None
        off = 0
        if full:
            pts = [(x, y) for x in range(0, last.width(), 9) for y in range(0, last.height(), 9)]
            off = sum(abs(last.pixelColor(x, y).lightness() - full.pixelColor(x, y).lightness()) for x, y in pts) / len(pts)
        self.ok(n > 20 and wait >= 3000 and off < 2, f"carte qui pousse : GIF lisible, {n} images, la dernière est la carte et reste (écart {off:.2f})")

    # la vraie fenêtre, avec de vraies touches et une vraie souris

    def open(self, m):
        w = self.app.add(m)
        w.resize(1300, 850)
        QTest.qWait(20)
        self.rest(w)
        return w
    def rest(self, w):
        w.canvas.step(1000)
        self.qt.processEvents()
    def at(self, w, t): c = w.canvas; return c.to_view(c.layout_.get(id_(w.editor.map, t)).frame.center()).toPoint()
    def mouse(self, c, kind, p, mod=NO, held=B.LeftButton):
        T = QEvent.Type
        t = {"down": T.MouseButtonPress, "move": T.MouseMove, "up": T.MouseButtonRelease}[kind]
        QApplication.sendEvent(c, QMouseEvent(t, P(p), P(c.mapToGlobal(QPoint(p))), B.NoButton if kind == "move" else B.LeftButton, B.NoButton if kind == "up" else held, mod))
    def drag(self, w, a, b, mod=NO):
        c = w.canvas
        a, b = P(a), P(b)
        # La touche peut se presser en route : posée avant, Maj sur une idée l'ajoute au choix.
        self.mouse(c, "down", a.toPoint(), mod if mod != SHIFT or not c.node_at(c.to_map(a)) else NO)
        for k in (0.1, 0.5, 1): self.mouse(c, "move", (a + (b - a) * k).toPoint(), mod)
        self.mouse(c, "up", b.toPoint(), mod)
        self.rest(w)

    def test_window(self):
        w = self.open(MindMap(I("C", I("a", "a1", "a2", "a3"), I("b", "b1")), two_sided=False))
        c, e = w.canvas, w.editor
        def id(t): return id_(e.map, t)
        def click(t, mod=NO): QTest.mouseClick(c, B.LeftButton, mod, self.at(w, t)); self.rest(w)
        def key(k, mod=NO): QTest.keyClick(c.field or c, k, mod); self.rest(w)
        def kids(t): return [k.text for k in named(e.map, t).children]
        click("a1"); click("a3", CTRL)
        self.ok(set(e.chosen) == {id("a1"), id("a3")}, "souris : Ctrl+clic ajoute au choix")
        click("a3", CTRL)
        self.ok(e.chosen == [id("a1")], "souris : Ctrl+clic une seconde fois retire")
        f = c.to_view(c.layout_.get(id("a1")).frame).united(c.to_view(c.layout_.get(id("a3")).frame)).adjusted(8, -6, 8, 6)
        self.drag(w, f.topRight(), f.bottomLeft() + P(20, 0), SHIFT)
        self.ok(set(e.chosen) == {id("a1"), id("a2"), id("a3")}, "souris : Maj+glisser entoure les idées")
        self.drag(w, self.at(w, "a2"), self.at(w, "b"))
        self.ok(kids("b") == ["b1", "a1", "a2", "a3"] and len(e.chosen) == 3, "souris : glisser l'une emporte tout le choix")
        click("a2")
        self.ok(e.chosen == [id("a2")], "souris : un clic simple ne garde que l'idée cliquée")
        self.drag(w, self.at(w, "a"), self.at(w, "b1"), ALT)
        self.ok(len(e.map.arrows) == 1 and (e.map.arrows[0].frm, e.map.arrows[0].to) == (id("a"), id("b1")), "souris : Alt+glisser tire une flèche sans rien déplacer")
        v = c.renderer().curve(e.map.arrows[0])
        QTest.mouseClick(c, B.LeftButton, NO, c.to_view(v.at(0.5)).toPoint())
        self.ok(c.arrow == e.map.arrows[0].id, "souris : cliquer une flèche la choisit")
        key(K.Key_Delete)
        self.ok(not e.map.arrows and e.map.root.count == 7, "clavier : supprimer n'enlève que la flèche choisie")

        img, d = QImage(240, 120, QImage.Format.Format_RGB32), QMimeData()
        img.fill(0xAA5522)
        d.setData("image/png", QByteArray(pictures.encode(img)))
        click("b1")
        self.ok(c.take(d, e.selection) and e.current.picture.width == 220, "coller : une image habille l'idée choisie")
        self.rest(w)
        n = c.layout_.get(e.selection)
        g = c.to_view(render.grip(n, n.frame).center())
        self.drag(w, g, g + P(60 * c.scale, 0))
        self.ok(abs(e.current.picture.width - 280) <= 2 and abs(e.current.picture.height - 140) <= 1, "souris : la poignée agrandit l'image sans la déformer")
        d = QMimeData()
        d.setText("https://exemple.fr/page")
        c.take(d, e.selection)
        self.ok((e.current.link, e.current.text) == ("https://exemple.fr/page", "exemple.fr/page"), "coller : une adresse web devient un lien")
        c.isolate(id("b"))
        self.ok(c.layout_.nodes[0].id == id("b") and len(c.layout_.nodes) == named(e.map, "b").count, "isoler : la branche seule à l'écran")
        c.isolate(None)
        w.header.search.setText("a2")
        w.toggle_filter()
        self.ok(len(c.layout_.nodes) == 3, "filtre : à l'écran, le résultat et ses parents")
        w.toggle_filter(); w.clear_search()
        self.ok(len(c.layout_.nodes) == e.map.root.count and c.hits is None, "filtre levé : tout revient")
        self.close(w)

    def test_typing(self):
        w = self.open(MindMap(I("C"), two_sided=False))
        c, e = w.canvas, w.editor
        def key(k, mod=NO): QTest.keyClick(c.field or c, k, mod)
        def say(s):
            for x in s: QTest.keyClick(c.field or c, x)
        def kids(): return [k.text for k in e.map.root.children]
        key(K.Key_Tab); say("un"); key(K.Key_Return); key(K.Key_Return); say("deux"); key(K.Key_Return)
        self.ok(kids() == ["un", "deux"] and not c.field, "clavier : Tab, écrire, Retour, Retour, écrire")
        key(K.Key_Return)
        self.ok(isinstance(c.field, Field) and kids() == ["un", "deux", ""], "annuler : une idée neuve attend son texte")
        w.undo(True)
        self.ok(kids() == ["un", "deux"] and not c.field, "annuler : l'idée neuve encore vide s'en va")
        key(K.Key_F2)
        w.undo(True)
        self.ok(kids() == ["un"] and not c.field, "annuler : texte ouvert sans frappe, la dernière action s'annule")
        w.undo(False)
        e.select(e.map.root.children[1].id)
        key(K.Key_F2); say("x")
        self.ok(kids() == ["un", "deuxx"], "écrire : la carte suit chaque lettre")
        w.undo(True)
        self.ok(kids() == ["un", "deux"] and c.field, "annuler : les frappes d'abord, le texte reste ouvert")
        key(K.Key_Escape)
        say("neuf"); key(K.Key_Tab); say("sous"); key(K.Key_Escape)
        self.ok(kids() == ["un", "neuf"] and not e.map.root.children[1].children, "clavier : écrire remplace, Tab enchaîne un enfant, Échap y renonce")
        n = len(e._undo)
        key(K.Key_F2); say("abcd"); key(K.Key_Return)
        self.ok(len(e._undo) == n + 1 and kids()[1] == "neufabcd", "annuler : une saisie = une étape")
        key(K.Key_F2); key(K.Key_Return, SHIFT); say("b"); key(K.Key_Return)
        self.ok(kids()[1] == "neufabcd\nb", "écrire : Maj+Retour va à la ligne")
        w.split()
        self.ok(kids() == ["un", "neufabcd", "b"], "scinder : une idée par ligne")
        base = e.map
        e.choose([e.map.root.children[0].id, e.map.root.children[1].id])
        w.summarize(); say("bilan"); key(K.Key_Return)
        s = named(e.map, "bilan")
        self.ok(len(s.gathers) == 2, "accolade : choisir, réunir, écrire")
        w.undo(True)
        self.ok(e.map == base, "accolade : un seul Ctrl+Z retire tout")
        prefs.set("note", True)
        w.arrange()
        e.select(e.map.root.children[0].id)
        page = w.note.pages[0]
        page.setFocus()
        QTest.keyClicks(page, "note")
        self.ok(e.current.note == "note", "fiche : la note s'écrit dans l'idée")
        w.note.commit()
        w.undo(True)
        self.ok(not named(e.map, "un").note, "fiche : Ctrl+Z la retire")
        self.close(w)

    def test_loose(self):
        w = self.open(MindMap(I("C", I("a", "a1"), "b"), two_sided=False))
        c, e = w.canvas, w.editor
        def id(t): return id_(e.map, t)
        def place(t): return c.layout_.get(id(t)).frame.topLeft()
        def near(a, b): return abs(a.x() - b.x()) < 2 and abs(a.y() - b.y()) < 2
        a, k, p = place("a"), place("a1"), self.at(w, "a")
        go = P(30, 180) * c.scale
        self.drag(w, p, P(p) + go, SHIFT)
        self.ok(near(place("a"), a + P(30, 180)) and near(place("a1"), k + P(30, 180)) and e.map.parent(id("a")).id == e.map.root.id, "pose libre : Maj+glisser laisse l'idée là, sa branche suit")
        m = back(e.map, "mm")
        self.ok(MindMap.load(e.map.dump()) == e.map and named(m, "a").spot is not None, "pose libre : gardée dans .ramure et .mm")
        w.undo(True)
        self.rest(w)
        self.ok(near(place("a"), a) and not named(e.map, "a").spot, "pose libre : Ctrl+Z la remet à sa place")
        w.toggle_loose()
        self.drag(w, self.at(w, "a1"), self.at(w, "b"))
        self.ok(e.map.parent(id("a1")).text == "b" and not named(e.map, "a1").spot, "pose libre : lâchée sur une idée, elle s'y range")
        self.close(w)

    def test_patch(self):
        self.ok([patch.guess(*x) for x in (("SAW", "IN"), ("ENV", "CV"), ("GATE", None), ("MIDI OUT", "MIDI IN"), ("1V/OCT",))] == ["audio", "cv", "gate", "midi", "cv"], "patch : signal deviné d'après les prises")
        w = self.open(MindMap(I("C"), two_sided=False))
        c, e = w.canvas, w.editor
        w.toggle_patch()
        for n in (0, 1): e.select(e.map.root.id); w.add_module(patch.MODULES[n])
        self.rest(w)
        def hole(t, j):
            n = c.layout_.get(id_(e.map, t))
            return c.to_view(render.hole(next(x for x in patch.jacks(n.idea) if x.name == j), n, n.frame))
        self.drag(w, hole("VCF", "IN"), hole("VCO", "SAW"))
        a = e.map.arrows[0] if e.map.arrows else None
        self.ok(a and (a.frm, a.plug, a.to, a.socket, a.kind) == (id_(e.map, "VCO"), "SAW", id_(e.map, "VCF"), "IN", "audio"), "patch : tiré à l'envers, le câble va quand même de la sortie à l'entrée")
        self.drag(w, hole("VCO", "PULSE"), hole("VCF", "IN"))
        self.drag(w, hole("VCO", "PULSE"), hole("VCF", "OUT"))
        self.ok(len(e.map.arrows) == 1, "patch : prise occupée, deux sorties : refusé")
        s = patch.sheet(e.map)
        self.ok(s.startswith("AUDIO") and "VCO · SAW" in s and "→  VCF · IN" in s, "patch : feuille rangée par signal")
        self.ok(MindMap.load(e.map.dump()) == e.map and back(e.map, "mm").arrows[0].kind == "audio", "patch : gardé dans .ramure et .mm")
        self.close(w)

    def test_tools(self):
        w = self.open(MindMap(I("C", I("a", "a1"), "b")))
        e, t = w.editor, w.toolbox
        base = e.map
        e.select(id_(e.map, "a"))
        t.italic()
        t.whole = True
        t.spread()
        self.ok(e.map.level(1) == Look(italic=True) and e.current.look.empty, "niveau : « comme l'idée » donne son habit à toutes")
        t.bigger(3); t.bold()
        self.ok(e.map.level(1) == Look(bold=False, italic=True, size=16) and all(k.look.empty for k in e.map.root.children), "niveau : la boîte règle le niveau, pas l'idée")
        while e.undo_name: w.undo(True)
        self.ok(e.map == base, "niveau : Ctrl+Z revient au départ")
        t.whole = False
        next(x for x in t.cells if x.help == "Priorité 1").act()
        next(x for x in t.cells if x.help == "Priorité 2").act()
        self.ok(e.current.icons == ["full-2"], "tampons : une seule priorité à la fois")
        t.keep_style("Mien", Look(ink="#FF0000"))
        self.ok(e.current.style == "Mien" and e.map.look(e.current, 1).ink == "#FF0000", "styles : l'habit gardé sous un nom")
        keys = [k.toString() for x in w.actions_.values() for k in x.shortcuts()]
        self.ok(len(keys) == len(set(keys)), "raccourcis : aucun en double")
        self.close(w)

    def test_game(self):
        prefs.set("mj", True)
        w = self.open(MindMap(I("C", I("Embuscade", I("A", attributes=[Attribute("PV", "5/5")]), "B"), I("Trésor", secret=True))))
        e = w.editor
        e.select(id_(e.map, "Embuscade"))
        w.enter_combat()
        self.ok(w.fight and len(w.fight.order) == 2 and w.journal.lines, "écran du MJ : les enfants entrent en combat, le journal le note")
        w.next_turn()
        w.toggle_open_dice()
        w.toggle_players()
        p = w.players
        self.ok(p and all(i.text != "Trésor" for i in p.mirror.map.root.all()), "vue des joueurs : l'idée voilée n'y est pas")
        w.roll_dice()
        QTest.qWait(1000)
        self.ok(not w.tray.rolling and e.selection in {id_(e.map, "A"), id_(e.map, "B")} and p.tray.now, "dés : le tirage choisit une idée, les joueurs voient le lancer")
        e.select(id_(e.map, "A"))
        w.show_big()
        self.ok(p.shown == id_(e.map, "A") and not p.grab().isNull(), "vue des joueurs : une idée en grand")
        w.toggle_curtain()
        self.ok(p.curtain, "vue des joueurs : rideau")
        w.keep_journal()
        j = next(i for i in e.map.root.children if i.text.startswith("Journal du"))
        self.ok(j.secret and "Combat" in j.note and not w.journal.lines, "journal : rangé dans la carte, voilé")
        w.toggle_players()
        self.ok(w.players is None, "vue des joueurs : se referme")
        self.close(w)

    def test_conductor(self):
        w = self.open(MindMap(I("C", I("intro", seconds=60.0), I("interview", "q1")), two_sided=False))
        w.editor.select(id_(w.editor.map, "interview"))
        w.toggle_conductor()
        c = w.conductor
        self.ok(c.at == 2, "conducteur : s'ouvre sur l'idée choisie")
        QTest.keyClick(c, K.Key_Right)
        QTest.keyClick(c, K.Key_Space)
        self.ok(c.at == 3 and c.busy, "conducteur : flèche pour avancer, Espace lance le chronomètre")
        QTest.keyClick(c, K.Key_Escape)
        self.ok(not w.conducting and w.air_key.lit, "conducteur : Échap revient à la carte, l'émission continue")
        w.editor.select(id_(w.editor.map, "intro"))
        w.toggle_conductor()
        self.ok(c.step.idea.text == "q1", "conducteur : rouvert en cours d'émission, il reprend où il en était")
        QTest.keyClick(c, K.Key_R)
        self.ok(c.at == 0 and not c.busy and not c.grab().isNull(), "conducteur : R remet à zéro")
        w.toggle_conductor()
        self.close(w)

    def test_flash(self):
        one, two, made = Editor(), Editor(), []
        one.load(MindMap(I("C", "a")))
        two.load(MindMap(I("D")))
        one.select(one.map.root.children[0].id)
        base, f = one.map, Flash(lambda: [(one, "Une"), (two, "Deux")], made.append)
        f.aim()
        self.ok([(s.map, s.branch) for s in f.slots] == [("Une", "À ranger"), ("Une", "sous « a »"), ("Deux", "À ranger")], "saisie éclair : À ranger, l'idée choisie, puis les autres cartes")
        self.ok(not f.send() and one.map == base, "saisie éclair : rien d'écrit, rien de rangé")
        f.field.setPlainText("idée un")
        f.send()
        self.ok(one.map.root.children[-1].children[0].text == "idée un" and one.selection == base.root.children[0].id, "saisie éclair : rangée sans toucher au choix en cours")
        one.undo()
        self.ok(one.map == base, "saisie éclair : Ctrl+Z la retire")
        for k in (K.Key_Tab, K.Key_Tab): QTest.keyClick(f.field, k)
        QTest.keyClicks(f.field, "ailleurs")
        QTest.keyClick(f.field, K.Key_Return)
        self.ok(two.map.root.children[0].children[0].text == "ailleurs", "saisie éclair : Tab change de carte, Retour range")
        f = Flash(lambda: [], made.append)
        f.field.setPlainText("seule")
        f.send()
        self.ok(made and made[0].root.text == "En vrac", "saisie éclair : sans carte ouverte, une carte neuve")

    def test_files(self):
        f = self.tmp / "carte.ramure"
        f.write_bytes(MindMap(I("C", "a")).dump())
        w = self.app.open(str(f))
        w.editor.select(w.editor.map.root.children[0].id)
        w.toggle_done()
        w.autosave()
        self.ok(MindMap.load(f.read_bytes()).root.children[0].done and not w.editor.modified, "fichier : enregistré tout seul")
        time.sleep(0.01)
        other = MindMap(I("ailleurs", "bien plus long"))
        f.write_bytes(other.dump())
        w.toggle_lamp()
        w.autosave()
        self.ok(MindMap.load(f.read_bytes()) == other and w.editor.modified and list(self.state.glob("*.ramure")), "fichier : changé ailleurs, il n'est pas écrasé et un brouillon est gardé")
        self.answer = 1
        w.save()
        self.ok(MindMap.load(f.read_bytes()).root.children[0].lamp and not list(self.state.glob("*.ramure")), "fichier : remplacé seulement si on le demande")
        self.close(w)
        w = self.app.add(MindMap(I("sans fichier")), changed=True)
        w.autosave()
        self.answer = 0
        self.ok(not w.close() and w in self.app.windows, "fermer : on peut renoncer")
        n = len(list(self.state.glob("*.ramure")))
        self.app.windows.remove(w)
        self.ok(n == 1 and self.app.recover() == 1 and self.app.windows[0].editor.map.root.text == "sans fichier" and self.app.windows[0].editor.modified, "arrêt brutal : le brouillon revient au départ suivant")
        self.answer = 1
        self.app.windows[0].close()
        self.app.windows.append(w)
        w.close()
        self.ok(not list(self.state.glob("*.ramure")), "fermer sans enregistrer : le brouillon part aussi")
        (self.tmp / "plan.md").write_text("# T\n- a\n  - b\n", "utf-8")
        w = self.app.open(str(self.tmp / "plan.md"))
        self.ok(w and w.path is None and w.editor.modified and w.editor.map.root.count == 3, "import : une carte neuve, l'original n'est jamais réécrit")
        self.close(w)

    def test_windows(self):
        if not WINDOWS: return
        for p in ("C:\\Mes sons\\été #1.wav", "D:/a b.mp3"): self.ok(from_uri(to_uri(p)) == p.replace("\\", "/"), f"windows : « {p} » fait l'aller-retour en adresse")
        self.ok(from_uri("file:/C:/x%20y.png") == "C:/x y.png", "windows : une adresse écrite par Freeplane")
        self.ok(remote(from_uri("file:////serveur/x.png")) and remote("\\\\serveur\\x") and not remote("C:\\x"), "windows : un import ne va pas chercher sur le réseau")
        self.ok((file_name('a<b>?"c. '), file_name("CON"), file_name("Console")) == ("a-b---c", "_CON", "Console"), "windows : noms de fichiers permis")
        self.ok(QFontInfo(mono(20)).family() == "DejaVu Sans Mono", "windows : la police d'Ubuntu est là")
        w = self.app.add(MindMap(I("T")))
        f, hit = Pen(w, lambda e: False), []
        w.actions_["deck"].triggered.connect(lambda: hit.append(1))
        f.show(); f.setFocus()
        QTest.sendKeyEvent(QTest.KeyAction.Click, f, K.Key_R, "@", CTRL | ALT)
        self.ok(f.toPlainText() == "@" and not hit, "windows : AltGr écrit le signe")
        self.close(w)

    def close(self, w): self.answer = 1; w.close(); QApplication.sendPostedEvents(None, QEvent.Type.DeferredDelete)


def run(qt):
    dress(qt)
    with tempfile.TemporaryDirectory(prefix="ramure-essai-") as tmp:
        os.environ["XDG_STATE_HOME"], os.environ["RAMURE_MODELES"] = tmp + "/etat", tmp + "/modeles"
        c = Checks(qt, tmp)
        c.app, c.answer, c.state = Ramure(qt), 1, Path(tmp) / "etat/Ramure/brouillons"
        # Personne n'est là pour répondre aux questions.
        dialogs.choose = lambda *a, **k: c.answer
        dialogs.tell = lambda *a, **k: None
        for n in [n for n in dir(c) if n.startswith("test_")]:
            try: getattr(c, n)()
            except Exception: c.bad += 1; print(f"✗ {n} s'est arrêté"); traceback.print_exc()
        print(f"\n{c.n} contrôles, " + ("tout va bien" if not c.bad else f"{c.bad} en échec"))
        sound.player.stop()
        return 1 if c.bad else 0
