"""Images dessinées pour le stand de tir (voir stand_tir.py) : cible de carton, impacts, pastilles, traces au sol, bruit, panneau de sortie.

La cible reprend le dessin métrique à tête, courant à l'entraînement IPSC : 45,7 x 76,2 cm, zones A, C et D. Les cotes sont en unités
de 0,635 mm, 720 en largeur ; le jeu a les mêmes (cible_ipsc.gd).
"""
import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy.ndimage import gaussian_filter

WIDE, TALL, UNIT = 720, 1200, .4572 / 720            # m par unité
OUTLINE = [(227, 0), (493, 0), (493, 231), (629, 231), (720, 321), (720, 968), (598, 1200), (122, 1200), (0, 968), (0, 321), (91, 231), (227, 231)]
HEAD = [(239, 248), (239, 12), (481, 12), (481, 248)]
BODY = [(98, 248), (622, 248), (708, 333), (708, 962), (592, 1181), (128, 1181), (12, 962), (12, 333)]
ZONE_C = [(234, 248), (484, 248), (588, 325), (588, 773), (517, 949), (203, 949), (132, 773), (132, 325)]
ZONES_A = [(282, 54, 438, 139, 14), (245, 330, 475, 769, 22)]                    # tête, corps : x0, y0, x1, y1, rayon des coins
LETTERS = [("A", 360, 97), ("C", 360, 193), ("A", 360, 592), ("C", 189, 592), ("C", 531, 592), ("D", 72, 592), ("D", 648, 592)]
WASHERS = [(122, 262), (598, 262), (150, 1168), (570, 1168)]                      # rondelles qui tiennent la cible


def noise(shape, slope, seed, stretch=(1, 1), low=0, high=1e9):
    """Bruit raccordable de moyenne nulle et d'écart-type 1 ; low, high : cycles par image."""
    fy, fx = np.fft.fftfreq(shape[0])[:, None] * shape[0] * stretch[0], np.fft.rfftfreq(shape[1])[None] * shape[1] * stretch[1]
    f = np.hypot(fy, fx)
    f[0, 0] = 1
    w = f ** -slope * np.exp(-(f / high) ** 2) * (np.clip(f / low, 0, 1) ** 3 if low else 1)
    a = np.fft.irfft2(np.fft.rfft2(np.random.default_rng(seed).standard_normal(shape)) * w, shape)
    a -= a.mean()
    return (a / a.std()).astype("f4")


def grain(n, high, slope, seed):
    """Bruit fractal en niveaux de gris, huit motifs par image : même allure que le bruit calculé de Blender."""
    return np.clip(127.5 + 29.3 * noise((n, n), slope, seed, low=6, high=high), 0, 255).astype("u1")


# --- cible ----------------------------------------------------------------------------------------------------------

def rounded(poly, r, n=8):
    """Polygone aux coins arrondis, un arc de n points par sommet."""
    out = []
    for i, p in enumerate(poly):
        p, a, b = (np.array(q, float) for q in (p, poly[i - 1], poly[(i + 1) % len(poly)]))
        u, v = (a - p) / np.linalg.norm(a - p), (b - p) / np.linalg.norm(b - p)
        d = r / np.tan(np.arccos(np.clip(u @ v, -1, 1)) / 2)
        t = np.linspace(0, 1, n)[:, None]
        out += list((1 - t) ** 2 * (p + u * d) + 2 * t * (1 - t) * p + t * t * (p + v * d))
    return out


def dashes(draw, pts, k, closed=True, on=9.5, off=6.5, width=3.0):
    pts = [np.array(p, float) for p in pts] + ([np.array(pts[0], float)] if closed else [])
    done, lit = 0.0, True
    for a, b in zip(pts, pts[1:]):
        long, t = np.linalg.norm(b - a), 0.0
        while t < long - 1e-6:
            step = min((on if lit else off) - done, long - t)
            if lit:
                p, q = a + (b - a) * t / long, a + (b - a) * (t + step) / long
                draw.line([*(p * k), *(q * k)], 255, round(width * k))
            t, done = t + step, done + step
            if done >= (on if lit else off) - 1e-6:
                done, lit = 0.0, not lit


def target(w=2048):
    """Carton kraft à cannelures verticales, lignes pointillées et lettres."""
    k = w / WIDE
    h = round(TALL * k)
    r = np.random.default_rng(5)
    x = np.arange(w)[None] / k * UNIT * 1000                                       # mm
    flute = np.sin(2 * np.pi * x / 7.1 + 1.2 * np.sin(x / 41) + .8 * np.sin(x / 17 + 2))
    a = 1.9 * flute * np.clip(1 + .5 * noise((h, w), 1.6, 1, (.25, 1)), 0, 2.2)
    a = a + 2.2 * noise((h, w), .35, 2, (1, .35)) + 2.0 * noise((h, w), 1.0, 3) + 2.4 * noise((h, w), 1.9, 4)
    rgb = np.array((200, 158, 114), "f4") + a[..., None] * np.array((1, 1.02, 1.04), "f4")
    im = Image.new("L", (w, h), 0)                                                  # fibres sombres et claires
    d = ImageDraw.Draw(im)
    for _ in range(5200):
        cx, cy, t, long = r.uniform(0, w), r.uniform(0, h), r.normal(0, .5), r.uniform(5, 26)
        d.line([cx, cy, cx + long * np.cos(t), cy + long * np.sin(t)], int(r.uniform(40, 150)), 1)
    fibre = np.asarray(im, "f4") / 255
    rgb -= (fibre * 26)[..., None] * np.where(np.roll(fibre, 700, 0) > 0, -1, 1)[..., None]
    im = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(im)
    for x0, y0, x1, y1, q in ZONES_A:
        dashes(d, rounded([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], q), k)
    c = rounded(ZONE_C, 16)
    dashes(d, c[8:] + c[:1], k, False), dashes(d, rounded(BODY, 16), k), dashes(d, HEAD, k, False)
    for s, px, py in LETTERS:
        d.text((px * k, py * k), s, 255, ImageFont.load_default(round(40 * k)), "mm")
    ink = gaussian_filter(np.asarray(im, "f4") / 255, .8)
    ink = np.clip(ink * (1 - .10 * np.clip(noise((h, w), .8, 9), 0, 2)), 0, 1)[..., None]
    return np.clip(rgb * (1 - ink) + np.array((30, 26, 24), "f4") * ink, 0, 255).astype("u1")


def washers(im):
    """Rondelles de fixation dessinées sur la cible, éclairées d'en haut, avec leur ombre."""
    im = im.astype("f4")
    k = im.shape[1] / WIDE
    for cx, cy in WASHERS:
        n = int(96 * k)
        x0, y0 = int(cx * k) - n // 2, int(cy * k) - n // 2
        x0, y0 = max(x0, 0), max(y0, 0)
        win = np.s_[y0:min(y0 + n, im.shape[0]), x0:min(x0 + n, im.shape[1])]
        y, x = np.mgrid[win]
        x, y = (x + .5 - cx * k) * UNIT / k * 1000, (y + .5 - cy * k) * UNIT / k * 1000      # mm
        d = np.hypot(x, y)
        cast = np.exp(-(np.clip(np.hypot(x, y - 2.6) - 17.5, 0, None) / 2.2) ** 2)[..., None]
        a = im[win] * (1 - .38 * cast)
        lean = np.where(d > 16, (d - 16) / 2.5, np.where((d > 5.6) & (d < 7), 1, 0))          # bord et vis : la pente prend la lumière
        tone = 168 * (1 - .30 * lean * y / np.maximum(d, 1)) * np.where(d < 6.2, 1.05, 1)
        cover = np.clip((18.4 - d) / .5, 0, 1)[..., None]
        im[win] = a * (1 - cover) + tone[..., None] * np.array((1, 1, .97)) * cover
    return np.clip(im, 0, 255).astype("u1")


def holes(n=160, count=6):
    """Trous de 9 mm dans le carton, côte à côte : bord déchiré, bague sombre laissée par la balle. 24 mm par case, avec transparence."""
    out = []
    for i in range(count):
        r = np.random.default_rng(40 + i)
        y, x = np.mgrid[0:n, 0:n]
        x, y = (x + .5 - n / 2) * 24 / n, (y + .5 - n / 2) * 24 / n                   # mm
        d, a = np.hypot(x, y), np.arctan2(y, x)
        edge = 3.55 + sum(r.normal(0, .30 / m ** .6) * np.sin(m * a + r.uniform(0, 6.3)) for m in range(2, 12))
        tears = sum(r.uniform(.5, 2.2) * np.exp(-((np.angle(np.exp(1j * (a - r.uniform(-3.1, 3.1)))) / r.uniform(.05, .13)) ** 2)) for _ in range(r.integers(3, 7)))
        rough = gaussian_filter(r.normal(0, 1, (n, n)), 1.1) * .55
        hole = np.clip((edge + .35 * tears - d + rough) / .22, 0, 1)
        fray = np.clip((edge + 1.0 + tears - d + 1.6 * rough) / .5, 0, 1)              # carton arraché, plus clair
        ring = np.exp(-(np.clip(d - 4.5, 0, None) / .75) ** 2) * np.clip(.75 + rough, 0, 1)
        color = np.array((66, 58, 52), "f4") * np.ones((n, n, 1), "f4")
        color = color * (1 - .55 * fray[..., None]) + np.array((176, 146, 112), "f4") * .55 * fray[..., None]
        alpha = np.maximum(.72 * ring, .85 * fray)
        color, alpha = color * (1 - hole[..., None]) + np.array((9, 8, 8), "f4") * hole[..., None], np.maximum(alpha, hole)
        out.append(np.dstack([color, 255 * alpha]))
    return np.clip(np.concatenate(out, 1), 0, 255).astype("u1")


def pasters(n=160, count=4):
    """Pastilles collées sur les trous après le décompte : carrés de papier kraft de 22 mm, posés à la main. 30 mm par case."""
    out = []
    for i in range(count):
        r = np.random.default_rng(70 + i)
        y, x = np.mgrid[0:n, 0:n]
        x, y = (x + .5 - n / 2) * 30 / n, (y + .5 - n / 2) * 30 / n
        side = np.maximum(np.abs(x), np.abs(y)) + .05 * noise((n, n), 1.2, i)
        cover = np.clip((11 - side) / .3, 0, 1)
        cast = .45 * np.exp(-(np.clip(np.maximum(np.abs(x), np.abs(y - .7)) - 10.6, 0, None) / .9) ** 2)
        crease = 5 * noise((n, n), 1.7, 20 + i) + 3 * noise((n, n), .5, 30 + i)
        paper = np.array(((188, 143, 96), (204, 164, 120), (178, 136, 92), (196, 152, 104))[i % 4], "f4") + crease[..., None]
        alpha = np.maximum(cover, cast * (1 - cover))
        out.append(np.dstack([paper * cover[..., None] / np.maximum(alpha, 1e-3)[..., None], 255 * alpha]))
    return np.clip(np.concatenate(out, 1), 0, 255).astype("u1")


# --- salle ----------------------------------------------------------------------------------------------------------

def scuffs(n=4096, side=6.0):
    """Traces de semelles, frottements et poussières sur un sol de `side` mètres, raccordable : blanc là où il est net."""
    r, k = np.random.default_rng(12), n / side
    im = np.zeros((n, n), "f4")

    def stroke(pts, width, dark):
        for ox in (-n, 0, n):
            for oy in (-n, 0, n):
                q = pts + (ox, oy)
                x0, y0 = np.maximum(np.floor(q.min(0) - width - 3).astype(int), 0)
                x1, y1 = np.minimum(np.ceil(q.max(0) + width + 3).astype(int), n)
                if x1 <= x0 or y1 <= y0:
                    continue
                m = np.zeros((y1 - y0, x1 - x0), "u1")
                cv2.polylines(m, [np.round((q - (x0, y0)) * 8).astype(np.int32)], False, 255, max(1, int(width)), cv2.LINE_AA, 3)
                worn = cv2.resize(r.random((max(2, (y1 - y0) // 5), max(2, (x1 - x0) // 5))).astype("f4"), (x1 - x0, y1 - y0), interpolation=cv2.INTER_CUBIC)
                im[y0:y1, x0:x1] = np.maximum(im[y0:y1, x0:x1], m / 255 * dark * np.clip(1.5 * worn, .15, 1))

    def axes(a):
        return np.array((np.cos(a), np.sin(a))), np.array((-np.sin(a), np.cos(a)))

    for _ in range(620):                                                              # coups de semelle : arcs courts, souvent par deux ou trois
        c, (u, v), long, bend = r.uniform(0, n, 2), axes(r.uniform(0, 6.28)), r.gamma(2.2, .035) * k, r.normal(0, .9)
        t = np.linspace(-.5, .5, 14)[:, None]
        base = c + t * long * u + (t ** 2 - .08) * long * bend * v
        for j in range(r.integers(1, 5)):
            stroke(base + v * j * r.uniform(.004, .012) * k + r.normal(0, .004 * k, 2), r.uniform(1.0, 4.5), r.uniform(.12, .75) ** 1.3)
    for _ in range(46):                                                               # longues traces : blocs poussés
        c, (u, v), long = r.uniform(0, n, 2), axes(r.normal(1.57, .35)), r.uniform(.4, 2.0) * k
        t = np.linspace(-.5, .5, 30)[:, None]
        stroke(c + t * long * u + np.cumsum(r.normal(0, .6, (30, 1)), 0) * v, r.uniform(1.5, 5), r.uniform(.06, .22))
    for _ in range(2600):
        cv2.circle(im, tuple(int(v) for v in r.uniform(4, n - 4, 2)), int(r.integers(1, 4)), float(r.uniform(.05, .35)), -1, cv2.LINE_AA)
    im = np.maximum(cv2.GaussianBlur(im, (0, 0), .8), 1.3 * cv2.GaussianBlur(im, (0, 0), 14))
    return np.round(255 * np.clip(1 - im, 0, 1)).astype("u1")


def pocks(seed, count, w=1080, h=1680):
    """Impacts d'une feuille de caoutchouc, un pixel par mm : rouge, creux ; vert, éclats clairs."""
    r = np.random.default_rng(seed)
    im = np.zeros((h, w, 3), "f4")
    y, x = np.mgrid[0:h, 0:w].astype("f4")
    spots = np.concatenate([r.normal((w / 2, .37 * h), (.15 * w, .14 * h), (int(count * .75), 2)), r.normal((w / 2, .18 * h), (.07 * w, .035 * h), (count // 6, 2)),
                            r.uniform((60, 60), (w - 60, h - 60), (count // 10, 2))])
    for cx, cy in spots:
        s, i, j = r.uniform(2.6, 5.0), int(cx), int(cy)
        win = np.s_[max(j - 22, 0):max(j + 22, 0), max(i - 22, 0):max(i + 22, 0)]
        a = np.arctan2(y[win] - cy, x[win] - cx)
        d = np.hypot(x[win] - cx, y[win] - cy) * (1 + .16 * np.sin(3 * a + r.uniform(0, 6)) + .10 * np.sin(7 * a + r.uniform(0, 6)))
        im[win][..., 0] = np.maximum(im[win][..., 0], np.clip((s - d) / 1.4, 0, 1))
        im[win][..., 1] = np.maximum(im[win][..., 1], np.clip(1 - np.abs(d - s * 1.35) / (.55 * s), 0, 1) * r.uniform(.15, .9))
    return np.round(255 * im).astype("u1")


def way_out():
    """Panneau de sortie de secours : silhouette qui court vers une porte, et flèche."""
    green, white = (0, 132, 72), (244, 250, 246)
    im = Image.new("RGB", (800, 400), green)
    d = ImageDraw.Draw(im)
    d.rectangle((430, 50, 570, 350), white)
    d.rectangle((452, 72, 548, 350), green)
    d.ellipse((345, 62, 397, 114), white)
    for a, b, w in (((352, 128), (318, 220), 46), ((350, 134), (410, 176), 22), ((410, 176), (446, 150), 20), ((345, 130), (286, 150), 22), ((286, 150), (262, 196), 20),
                    ((324, 214), (382, 258), 30), ((382, 258), (372, 338), 26), ((318, 214), (290, 284), 30), ((290, 284), (222, 300), 26)):
        d.line([a, b], white, w)
        for x, y in (a, b):
            d.ellipse((x - w / 2, y - w / 2, x + w / 2, y + w / 2), white)
    d.polygon([(610, 160), (680, 160), (680, 115), (760, 200), (680, 285), (680, 240), (610, 240)], white)
    return np.asarray(im)
