"""Un dessin tramé tiré d'un texte : le même titre donne toujours le même motif."""
import math

BAYER = ((0, 8, 2, 10), (12, 4, 14, 6), (3, 11, 1, 9), (15, 7, 13, 5))
M = (1 << 64) - 1


class Motif:
    def __init__(self, seed):
        # FNV-1a, comme sur Mac : une carte garde ses trames d'une machine à l'autre.
        h = 0xcbf29ce484222325
        for b in seed.strip(" \t\u00a0").lower().encode("utf-8", "replace"): h = ((h ^ b) * 0x100000001b3) & M
        h = ((h ^ (h >> 33)) * 0xff51afd7ed558ccd) & M
        h = ((h ^ (h >> 33)) * 0xc4ceb9fe1a85ec53) & M
        h ^= h >> 33
        def part(s): return ((h >> s) & 0xff) / 255
        self.family = (h >> 56) % 5
        self.a, self.b, self.phase = part(0), part(8), part(16) * 2 * math.pi
        self.cx, self.cy = part(24) * 1.6 - 0.8, part(32) * 1.6 - 0.8

    def ink(self, u, v):
        a, b, ph, sin, cos = self.a, self.b, self.phase, math.sin, math.cos
        if self.family == 0: x = 0.5 + 0.5 * sin((3 + a * 5) * u + ph) * cos((2 + b * 5) * v + ph / 3)
        elif self.family == 1: x = 0.5 + 0.5 * sin(math.hypot(u - self.cx, v - self.cy) * (9 + a * 12) - ph)
        elif self.family == 2: x = (v + 1) / 2 + 0.28 * sin((2 + a * 4) * u + ph) + 0.12 * sin((7 + b * 9) * u)
        elif self.family == 3: x = 1.05 - abs(v - 0.55 * sin((2 + a * 4) * u + ph) * cos((1 + b * 3) * u)) * (1.3 + b)
        else: x = 0.5 + 0.3 * sin((u + v) * (5 + a * 9) + ph) + 0.3 * sin((u - v) * (4 + b * 7))
        return min(1, max(0, x))

    def dots(self, cols, rows):
        """Les points encrés, ligne par ligne : (colonne, ligne)."""
        side, k = max(cols, rows), min(3, cols / rows)
        for y in range(rows):
            v = (y + 0.5 - rows / 2) / rows * 2
            for x in range(cols):
                if self.ink((x + 0.5 - cols / 2) / side * 2 * k, v) > (BAYER[y % 4][x % 4] + 0.5) / 16: yield x, y
