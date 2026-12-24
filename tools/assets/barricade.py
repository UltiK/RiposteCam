"""Matière de la barricade du stand de tir : panneau de bois OSB, copeaux dessinés un à un. Raccordable, 60 cm de côté.

Usage : python tools/assets/barricade.py (demande numpy, scipy, opencv et Pillow)
"""
from pathlib import Path

import cv2
import numpy as np

from dessins import noise

OUT = Path(__file__).parents[2] / "game/assets/decors/stand/osb.jpg"
SIDE = 600.0                                     # mm
WOODS = [(214, 180, 128), (203, 165, 112), (222, 194, 146), (188, 146, 96), (208, 172, 122), (170, 124, 80), (196, 150, 104)]


def board(n=2048, flakes=2600):
    k = n / SIDE
    r = np.random.default_rng(12)
    im = np.full((n, n, 3), (120, 84, 52), "f4")
    fibre = noise((1024, 1024), .55, 3, (.06, 1))      # serrée en travers du fil, étirée le long
    knots = noise((1024, 1024), 1.5, 4, (.2, 1))
    for i in range(flakes):
        long, wide = r.uniform(45, 125) * k / 2, r.uniform(5, 15) * k / 2
        a = np.pi / 2 + r.normal(0, .42) if r.random() < .8 else r.uniform(0, np.pi)      # la plupart dans la hauteur du panneau
        c, s = np.cos(a), np.sin(a)
        hx, hy = int(abs(long * c) + abs(wide * s)) + 4, int(abs(long * s) + abs(wide * c)) + 4
        cx, cy = r.integers(0, n, 2)
        y, x = np.mgrid[-hy:hy + 1, -hx:hx + 1].astype("f4")
        u, v = x * c + y * s, y * c - x * s                                                # le long du copeau, en travers
        iu, iv = (u + r.integers(0, 1024)).astype(int) % 1024, (v * 1.3 + r.integers(0, 1024)).astype(int) % 1024
        edge = wide * (1 + .10 * np.sin(u / long * r.uniform(2, 6) + i)) - np.abs(v)
        end = long + r.uniform(-.5, .5) * v + 1.6 * k * fibre[iv, (i * 37) % 1024] - np.abs(u)      # bouts cassés net, un peu de biais
        inside = np.minimum(edge, end)
        rows, cols = (np.arange(-hy, hy + 1) + cy) % n, (np.arange(-hx, hx + 1) + cx) % n
        at = np.ix_(rows, cols)
        under = im[at]
        under *= (1 - .26 * np.clip(1 + inside / (1.3 * k), 0, 1))[..., None]                # ombre au bord
        wood = np.array(WOODS[r.choice(len(WOODS), p=(.22, .2, .16, .13, .16, .05, .08))], "f4") * r.uniform(.92, 1.06)
        tone = 1 + .045 * fibre[iv, iu] + .04 * knots[iv, iu] + .05 * np.clip(1 - edge / (.7 * k), 0, 1) * np.sign(-v * c + 1e-3)
        cover = np.clip(inside, 0, 1)[..., None]
        im[at] = under * (1 - cover) + wood * tone[..., None] * cover
    im *= (1 + .035 * noise((n, n), 1.6, 8))[..., None]
    im += 2.5 * noise((n, n), .2, 9)[..., None]
    return np.clip(im, 0, 255).astype("u1")


if __name__ == "__main__":
    cv2.imwrite(str(OUT), board()[..., ::-1], [cv2.IMWRITE_JPEG_QUALITY, 86])
    print(OUT, OUT.stat().st_size)
