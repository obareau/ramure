"""Où se pose chaque idée. Centre de la carte en (0, 0), y vers le bas."""
from dataclasses import dataclass, replace

from PyQt6.QtCore import QPointF as P, QRectF as R

CLOUD = 14
BRACE = 44


@dataclass
class Placed:
    idea: object
    parent: str
    depth: int
    side: int
    frame: R
    hidden: int = 0
    edge: str = None
    veiled: bool = False
    @property
    def id(self): return self.idea.id
    def out(self, f): return P(f.right() if self.side > 0 else f.left(), f.center().y())
    def into(self, f): return P(f.left() if self.side > 0 else f.right(), f.center().y())


@dataclass
class Brace:
    inside: list
    members: list
    side: int


@dataclass
class Drop:
    parent: str
    before: str
    side: int


def union(rects):
    r = R()
    for k in rects: r = r.united(k)
    return r


class Layout:
    def __init__(self, map=None, size=None):
        self.nodes, self.index, self.bounds, self.cover, self.braces = [], {}, R(), {}, {}
        if map: self._place(map, size)
        self.parents = {n.parent for n in self.nodes}

    def get(self, id):
        k = self.index.get(id)
        return None if k is None else self.nodes[k]

    def _place(self, map, size):
        sizes, heights, reach = {}, {}, {}
        anyb = any(i.gathers for i in map.root.all())
        def gapx(d): return 92 if d == 0 else 62 if d == 1 else 44
        def gapy(d): return 26 if d == 0 else 12 if d == 1 else 5

        def gathered(kids):
            """Les accolades d'une fratrie, de la plus petite à la plus grande, avec les idées présentes à l'écran."""
            if not anyb or not any(k.gathers for k in kids): return []
            here = {k.id for k in kids if not k.gathers}
            l = [(s, [g for g in s.gathers if g in here]) for s in kids if s.gathers]
            return sorted([x for x in l if x[1]], key=lambda x: len(x[1]))

        def line(every, depth):
            """Les idées en file, avec le jeu qu'un résumé plus haut qu'elles réclame autour."""
            sums, gap = gathered(every), gapy(depth)
            ids = {s.id for s, _ in sums}
            kids = [k for k in every if k.spot is None and k.id not in ids]
            before, after = [0.0] * len(kids), [0.0] * len(kids)
            def ends(m):
                h = [n for n, k in enumerate(kids) if k.id in m]
                return (h[0], h[-1]) if h else None
            for s, m in sums:
                e = ends(m) if s.spot is None else None
                if not e: continue
                a, b = e
                have = (b - a) * gap + sum(before[n] + heights[kids[n].id] + after[n] for n in range(a, b + 1))
                miss = max(0, heights[s.id] - have)
                before[a] += miss / 2
                after[b] += miss / 2
            y, tops = 0.0, []
            for n, k in enumerate(kids):
                tops.append(y + before[n])
                y += before[n] + heights[k.id] + after[n] + gap
            mids = {}
            for s, m in sums:
                e = ends(m)
                if e: mids[s.id] = (tops[e[0]] - before[e[0]] + tops[e[1]] + heights[kids[e[1]].id] + after[e[1]]) / 2
            return kids, tops, max(0, y - gap), mids

        def dressed(i, depth):
            c = i.shallow()
            c.look = map.look(i, depth)
            c.children = []
            return c
        def block(kids, depth):
            for k in kids: measure(k, depth + 1)
            return line(kids, depth)[2]
        def measure(i, depth):
            s = sizes[i.id] = size(dressed(i, depth), depth)
            heights[i.id] = max(s[1], 0 if i.folded else block(i.children, depth)) + (CLOUD * 2 if i.cloud else 0)

        def add(i, parent, depth, side, frame):
            light = dressed(i, depth)
            if i.folded:
                for c in i.children:
                    for k in c.all(): self.cover[k.id] = i.id
            up = self.get(parent)
            self.index[i.id] = len(self.nodes)
            self.nodes.append(Placed(light, parent, depth, side, frame, i.count - 1 if i.folded else 0,
                                     light.look.edge or (up.edge if up else None), bool(up and (light.secret or up.veiled))))
            self.bounds = self.bounds.united(frame)

        def put(k, p, depth, side, f):
            """Pose une idée et toute sa branche."""
            start = len(self.nodes)
            add(k, p.id, depth, side, f)
            if not k.folded:
                mids = spread(k.children, k, depth, side, f.right() if side > 0 else f.left(), f.center().y())
                loose(k, depth, f)
                brace(k.children, k, depth, mids)
            if anyb:
                mine = self.nodes[start:]
                pad = CLOUD if any(n.idea.cloud for n in mine) else 0
                reach[k.id] = union(n.frame for n in mine).adjusted(-pad, 0, pad, 0)

        def brace(every, p, depth, mids):
            """Les résumés viennent en dernier, au large de tout ce qu'ils réunissent."""
            sums = gathered(every)
            for n, (s, m) in enumerate(sums):
                first = self.get(m[0])
                if not first: continue
                side = first.side
                inside = [k for k in m + [o.id for o, om in sums[:n] if set(om) <= set(m)] if self.get(k) and self.get(k).side == side]
                r = union(reach[k] for k in inside if k in reach)
                if s.spot is None:
                    w, h = sizes[s.id]
                    x = r.right() + BRACE if side > 0 else r.left() - BRACE - w
                    put(s, p, depth + 1, side, R(x, mids.get(s.id, r.center().y()) - h / 2, w, h))
                self.braces[s.id] = Brace(inside, m, side)
                self.bounds = self.bounds.united(r.adjusted(-BRACE / 2, 0, BRACE / 2, 0))

        def loose(p, depth, pf):
            for k in p.children:
                if k.spot is None: continue
                (w, h), s, c = sizes[k.id], k.spot, pf.center()
                put(k, p, depth + 1, -1 if s.left else 1, R(c.x() + s.x - (w if s.left else 0), c.y() + s.y - h / 2, w, h))

        def spread(every, p, depth, side, edge, mid):
            kids, tops, total, mids = line(every, depth)
            top = mid - total / 2
            for n, k in enumerate(kids):
                (w, h), x = sizes[k.id], edge + side * gapx(depth)
                put(k, p, depth + 1, side, R(x if side > 0 else x - w, top + tops[n] + (heights[k.id] - h) / 2, w, h))
            return {k: v + top for k, v in mids.items()}

        root = map.root
        w, h = sizes[root.id] = size(dressed(root, 0), 0)
        f = R(-w / 2, -h / 2, w, h)
        self.bounds = f
        add(root, None, 0, 1, f)
        right = [k for k in root.children if not map.two_sided or (k.side or 1) > 0]
        left = [k for k in root.children if map.two_sided and (k.side or 1) < 0]
        mids = {}
        for kids, side in ((right, 1), (left, -1)):
            block(kids, 0)
            mids.update(spread(kids, root, 0, side, f.right() if side > 0 else f.left(), 0))
        loose(root, 0, f)
        for kids in (right, left): brace(kids, root, 0, mids)

    def neighbour(self, id, way):
        """L'idée visible voisine quand on presse une flèche : left, right, up, down."""
        me = self.get(id)
        if not me: return None
        my = me.frame.center().y()
        def nearest(l):
            n = min(l, key=lambda n: abs(n.frame.center().y() - my), default=None)
            return n and n.id
        if way in ("left", "right"):
            want = 1 if way == "right" else -1
            # D'un résumé, on revient aux idées qu'il réunit ; au bout d'une branche, on passe au résumé.
            if me.depth > 0 and me.side != want:
                b = self.braces.get(id)
                return (nearest([self.get(k) for k in b.inside if self.get(k)]) if b else None) or me.parent
            kid = nearest([n for n in self.nodes if n.parent == id and n.side == want and n.id not in self.braces])
            if kid: return kid
            up = id
            while up:
                l = [(len(b.members), k) for k, b in self.braces.items() if b.side == want and up in b.inside]
                if l: return min(l)[1]
                up = self.get(up).parent if self.get(up) else None
            return None
        sign = 1 if way == "down" else -1
        l = [n for n in self.nodes if n.id != id and n.side == me.side and n.depth > 0 and me.depth > 0
             and (n.id in self.braces) == (id in self.braces) and (n.frame.center().y() - my) * sign > 0]
        # D'abord au même niveau ; à défaut, la plus proche en hauteur.
        return nearest([n for n in l if n.depth == me.depth]) or nearest(l)

    def drop(self, p, moving, two_sided):
        """Où tomberait une branche lâchée en `p`. Les idées de `moving` ne comptent pas."""
        free = [n for n in self.nodes if n.id not in moving]
        def kids(n, side): return [k for k in free if k.parent == n.id and k.side == side and k.idea.spot is None and k.id not in self.braces]
        def place(n):
            side = (-1 if two_sided and p.x() < n.frame.center().x() else 1) if n.depth == 0 else n.side
            nxt = next((k for k in kids(n, side) if k.frame.center().y() > p.y()), None)
            return Drop(n.id, nxt and nxt.id, side)
        for n in free:
            if n.frame.contains(p): return replace(place(n), before=None)
        best = None
        for n in free:
            for side in ((1, -1) if two_sided else (1,)) if n.depth == 0 else (n.side,):
                dx = (p.x() - (n.frame.right() if side > 0 else n.frame.left())) * side
                if not 0 <= dx < 340: continue
                l = [n] + kids(n, side)
                low, high = min(k.frame.top() for k in l), max(k.frame.bottom() for k in l)
                cost = dx + max(0, low - p.y(), p.y() - high) * 2
                if cost < 340 and (best is None or cost < best[0]): best = (cost, n)
        return place(best[1]) if best else None
