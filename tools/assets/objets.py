"""Pose des objets 3D sur la photo d'un lieu : les caches qu'elle n'offre pas (voir OBJECTS dans decors.py, qui appelle ce module).

Un objet est dessiné dans la projection de la photo, éclairé par les lampes relevées sur place, et fait de l'ombre au sol. Il devient ainsi
un morceau du décor comme un autre : relief, normales et matière compris. Modèles Poly Haven (CC0) ; la colonne d'affichage est faite ici.
"""
import json

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

MEAN = .30                                 # clarté moyenne des matières de la photo


def linear(im):
    return np.where(im < .04045, im / 12.92, ((im + .055) / 1.055) ** 2.4).astype("f4")


# --- modèles ----------------------------------------------------------------------------------------------------

def model(folder, name):
    """Modèle glTF : triangles (sommets, coordonnées de texture, normales) et textures."""
    g = json.loads((folder / f"{name}_2k.gltf").read_text())
    raw = (folder / f"{name}.bin").read_bytes()

    def read(i):
        a = g["accessors"][i]
        b = g["bufferViews"][a["bufferView"]]
        kind, n = {5126: "f4", 5123: "u2", 5125: "u4"}[a["componentType"]], {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[a["type"]]
        return np.frombuffer(raw, kind, a["count"] * n, b.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, n)

    parts = []
    for node in g["nodes"]:
        for q in g["meshes"][node["mesh"]]["primitives"]:
            i = read(q["indices"]).reshape(-1, 3).astype(int)
            at, uv, n = (read(q["attributes"][k]) for k in ("POSITION", "TEXCOORD_0", "NORMAL"))
            parts.append(((at + np.array(node.get("translation", (0, 0, 0)), "f4"))[i], uv[i], n[i]))
    maps = {k: cv2.imread(str(folder / f"{name}_{k}_2k.jpg"))[..., ::-1].astype("f4") / 255 for k in ("diff", "arm", "nor_gl")}
    return [np.concatenate(q) for q in zip(*parts)], {"color": linear(maps["diff"]), "ao": maps["arm"][..., 0], "normal": 2 * maps["nor_gl"] - 1}


def poster(w, h, top, low, title, lines, rays):
    """Affiche inventée : dégradé, étoile qui éclate ou disques, titre et deux lignes."""
    y, x = np.mgrid[0:h, 0:w].astype("f4")
    a = np.array(top, "f4") + (np.array(low, "f4") - np.array(top, "f4")) * (y / h)[..., None]
    dx, dy = x - w / 2, y - .40 * h
    d, turn = np.hypot(dx, dy) / w, np.arctan2(dy, dx)
    if rays:
        star = np.exp(-d / .10) + .55 * np.exp(-d / .33) * np.clip(np.cos(turn * 9) * np.cos(turn * 7 + 1), 0, 1) ** 2
        a += star[..., None] * np.array((255, 190, 225), "f4")
    else:
        for r, c in ((.36, (250, 196, 60)), (.25, (236, 92, 60)), (.13, (28, 60, 92))):
            a = np.where((np.hypot(dx, dy + .05 * h * (r - .2)) / w < r)[..., None], np.array(c, "f4"), a)
    im = Image.fromarray(np.clip(a, 0, 255).astype("u1"))
    draw = ImageDraw.Draw(im)
    for s, size, at, bold in [(title, .27, .60, 7), (lines[0], .062, .80, 1), (lines[1], .062, .87, 1)]:
        draw.text((w / 2, at * h), s, (255, 250, 245), ImageFont.load_default(size * w), "mm", stroke_width=bold)
    return np.asarray(im.filter(ImageFilter.GaussianBlur(1)), "f4") / 255


def column():
    """Colonne d'affichage éclairée de l'intérieur : profil tourné, trois affiches."""
    tall, wide, high = 3.2, 3072, 2520                      # hauteur en m, taille de la texture
    outline = [(0, 0), (.70, 0), (.70, .10), (.66, .14), (.66, .52), *[(.63, y) for y in np.linspace(.56, 2.62, 9)],
               (.69, 2.68), (.71, 2.90), (.66, 2.98), (.40, 3.14), (0, 3.2)]
    a = np.linspace(0, 2 * np.pi, 97)
    tris, uv, normals = [], [], []
    for (r0, y0), (r1, y1) in zip(outline, outline[1:]):
        slope = np.array((y1 - y0, r0 - r1)) / np.hypot(y1 - y0, r0 - r1)
        for a0, a1 in zip(a, a[1:]):
            q = [(r0, y0, a0), (r0, y0, a1), (r1, y1, a1), (r1, y1, a0)]
            for t in ((0, 1, 2), (0, 2, 3)):
                tris.append([(q[i][0] * np.sin(q[i][2]), q[i][1], q[i][0] * np.cos(q[i][2])) for i in t])
                uv.append([(q[i][2] / (2 * np.pi), 1 - q[i][1] / tall) for i in t])
                normals.append([(slope[0] * np.sin(q[i][2]), slope[1], slope[0] * np.cos(q[i][2])) for i in t])
    color = np.full((high, wide, 3), (.045, .05, .052), "f4")
    lit = np.zeros_like(color)
    k = high / tall
    y0, y1, w = int((tall - 2.52) * k), int((tall - .68) * k), int(.92 * wide / 3)
    arts = [((22, 6, 58), (196, 20, 96), "NOVA", ("vendredi et samedi", "jusqu'au lever du jour"), True),
            ((236, 226, 204), (226, 208, 176), "ÉTÉ", ("concerts en plein air", "entrée libre"), False),
            ((8, 34, 60), (18, 120, 128), "ONDES", ("festival de musiques", "au bord de l'eau"), True)]
    for i, art in enumerate(arts):
        x0 = int((i + .5) * wide / 3 - w / 2)
        glow = 1 - .22 * np.abs(np.linspace(-1, 1, w)) ** 3 - .10 * np.cos(np.linspace(0, 6 * np.pi, w))      # tubes derrière l'affiche
        lit[y0:y1, x0:x0 + w] = linear(poster(w, y1 - y0, *art)) * glow[None, :, None]
        color[y0:y1, x0:x0 + w] = .06
    return [np.array(q, "f4") for q in (tris, uv, normals)], {"color": color, "light": lit}


def put(mesh, at, turn=0, scale=1, paint=1, shine=0):
    """Triangles posés au sol dans le repère du jeu. at : (x, z) ; paint : teinte appliquée à la matière ; shine : force de la lumière propre."""
    (tri, uv, n), maps = mesh
    a, s = np.radians(turn), np.broadcast_to(np.array(scale, "f4"), 3)
    spin = np.array([[np.cos(a), 0, -np.sin(a)], [0, 1, 0], [np.sin(a), 0, np.cos(a)]], "f4")
    n = (n / s) @ spin
    return {"tri": ((tri * s) @ spin + np.array((at[0], 0, at[1]), "f4")).astype("f4"), "uv": uv,
            "n": n / np.linalg.norm(n, axis=-1, keepdims=True), "maps": maps, "paint": np.array(paint, "f4"), "shine": shine}


# --- dessin -----------------------------------------------------------------------------------------------------

def fill(points, far, shape):
    """Numéro (à partir de 1) du triangle le plus proche dans chaque pixel, 0 sans triangle. points : (n, 3, 2) en pixels."""
    out = np.zeros(shape, "f4")
    p = np.round(points * 16).astype(np.int32)
    for i in np.argsort(-far):
        cv2.fillConvexPoly(out, p[i], float(i + 1), cv2.LINE_8, 4)
    return out.astype(int)


def hidden(o, pts, d):
    """Points que l'objet prive de la lumière venant de la direction d, en projection parallèle."""
    d = np.array(d, "f4") / np.linalg.norm(d)
    u = np.cross(d, (0, 0, 1) if abs(d[1]) > .9 else (0, 1, 0))
    axes = np.stack([u / np.linalg.norm(u), np.cross(d, u / np.linalg.norm(u)), d], 1).astype("f4")
    q, p, k = o["tri"] @ axes, pts @ axes, 50
    low = q[..., :2].min((0, 1)) - .04
    w, h = (np.ptp(q[..., :2], axis=(0, 1)) * k + 6).astype(int)
    ids = fill((q[..., :2] - low) * k - .5, -q[..., 2].mean(1), (h, w))
    x, y = ((p[..., :2] - low) * k).astype(int).T
    ok = (x >= 0) & (y >= 0) & (x < w) & (y < h)
    ok[ok] = ids[y[ok], x[ok]] > 0
    t, p = q[ids[y[ok], x[ok]] - 1], p[ok]
    n = np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0])
    n[:, 2] = np.where(np.abs(n[:, 2]) < 1e-6, 1e-6, n[:, 2])
    z = t[:, 0, 2] - ((p[:, :2] - t[:, 0, :2]) * n[:, :2]).sum(1) / n[:, 2]                # hauteur du triangle au-dessus du point
    r = np.zeros(len(pts), bool)
    r[ok] = np.clip(z, t[..., 2].min(1), t[..., 2].max(1)) > p[:, 2] + .03
    return r


def around(d, spread, n, seed=0):
    """Directions voisines, pour des ombres aux bords doux."""
    d = np.array(d, "f4")
    return d + np.random.default_rng(seed).normal(0, spread, (n, 3)) * np.linalg.norm(d)


def shadow(objects, P, n, lamps, ambient):
    """Part de lumière que les objets laissent à chaque point du décor (P, normale n)."""
    whole = np.full(P.shape[:2], ambient[0], "f4")
    left = whole.copy()
    rng = np.random.default_rng(1)
    a, b = rng.random(40) * 2 * np.pi, np.sqrt((np.arange(40) + .5) / 40)
    dome = np.stack([b * np.cos(a), np.sqrt(1 - b * b), b * np.sin(a)], 1)                 # directions selon leur poids sur un sol horizontal
    near = [np.linalg.norm(P - o["tri"].mean((0, 1)), axis=-1) < 9 for o in objects]
    for o, m in zip(objects, near):
        shut = np.mean([hidden(o, P[m], d) for d in dome], 0)
        left[m] *= 1 - shut * np.clip(n[m][:, 1], 0, 1)
    for at, power, _ in lamps:
        l = np.array(at) - P
        far = np.linalg.norm(l, axis=-1)
        e = power * np.maximum((l * n).sum(-1), 0) / far ** 3
        whole += e
        for o, m in zip(objects, near):
            e[m] *= 1 - np.mean([hidden(o, P[m], d) for d in around(np.array(at) - o["tri"].mean((0, 1)), .012, 6)], 0)
        left += e
    return left / whole


def render(o, eye, grid, lamps, ambient, fine=2):
    """Objet vu de l'œil sur une grille (pixels par degré, cap et hauteur du coin, largeur, hauteur). Renvoie la fenêtre touchée, puis la
    couverture, la lumière RVB, la distance et la normale dans cette fenêtre. ambient : force et couleur de la lumière diffuse."""
    k, lon, lat, width, height = grid
    q = o["tri"] - (0, eye, 0)
    x = (np.degrees(np.arctan2(q[..., 0], -q[..., 2])) - lon) * k
    y = (lat - np.degrees(np.arctan2(q[..., 1], np.hypot(q[..., 0], q[..., 2])))) * k
    x0, y0 = max(int(x.min()) - 1, 0), max(int(y.min()) - 1, 0)
    x1, y1 = min(int(x.max()) + 2, width), min(int(y.max()) + 2, height)
    w, h = (x1 - x0) * fine, (y1 - y0) * fine
    ids = fill(np.stack([x - x0, y - y0], -1) * fine - .5, np.linalg.norm(q.mean(1), axis=-1), (h, w))
    ys, xs = np.nonzero(ids)
    i = ids[ys, xs] - 1

    # Point exact de chaque triangle sous chaque pixel, d'où texture et normale.
    a, b = np.radians(lon + (x0 + (xs + .5) / fine) / k), np.radians(lat - (y0 + (ys + .5) / fine) / k)
    v = np.stack([np.sin(a) * np.cos(b), np.sin(b), -np.cos(a) * np.cos(b)], -1)
    e1, e2 = q[i, 1] - q[i, 0], q[i, 2] - q[i, 0]
    N = np.cross(e1, e2)
    face = (N * v).sum(-1)
    r = (N * q[i, 0]).sum(-1) / np.where(np.abs(face) < 1e-9, 1e-9, face)
    low, high = np.linalg.norm(q[i], axis=-1).min(1), np.linalg.norm(q[i], axis=-1).max(1)
    r = np.clip(r, low - .02, high + .02)                                                  # triangles vus par la tranche
    c = np.cross(r[:, None] * v - q[i, 0], N) / np.maximum((N * N).sum(-1), 1e-12)[:, None]
    g1, g2 = np.clip(-(c * e2).sum(-1), -.3, 1.3)[:, None], np.clip((c * e1).sum(-1), -.3, 1.3)[:, None]
    mix = lambda t: t[i, 0] * (1 - g1 - g2) + t[i, 1] * g1 + t[i, 2] * g2
    maps, uv, n = o["maps"], mix(o["uv"]), mix(o["n"])
    H, W = maps["color"].shape[:2]
    table = [np.pad((uv[:, j] % 1 * t - .5).astype("f4"), (0, -len(i) % 4096)).reshape(-1, 4096) for j, t in ((0, W), (1, H))]
    pick = lambda m: cv2.remap(m, *table, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE).reshape(table[0].size, -1)[:len(i)]
    unit = lambda t: t / np.maximum(np.linalg.norm(t, axis=-1, keepdims=True), 1e-9)
    if "normal" in maps:
        d1, d2 = o["uv"][i, 1] - o["uv"][i, 0], o["uv"][i, 2] - o["uv"][i, 0]
        side = np.sign(d1[:, :1] * d2[:, 1:] - d2[:, :1] * d1[:, 1:])
        m = pick(maps["normal"])
        n = m[:, :1] * unit(side * (e1 * d2[:, 1:] - e2 * d1[:, 1:])) - m[:, 1:2] * unit(side * (e2 * d1[:, :1] - e1 * d2[:, :1])) + m[:, 2:] * n
    n = unit(n)
    n = np.where(((n * v).sum(-1) > 0)[:, None], -n, n)

    P = r[:, None] * v + (0, eye, 0)
    dim = (.8 + .2 * n[:, 1]) * (1 - .55 * np.exp(-P[:, 1] / .25)) * (pick(maps["ao"])[:, 0] if "ao" in maps else 1)
    light = ambient[0] * dim[:, None] * np.array(ambient[1])
    for at, power, color in lamps:
        l = np.array(at) - P
        e = power * np.maximum((l * n).sum(-1), 0) / np.linalg.norm(l, axis=-1) ** 3
        e *= 1 - np.mean([hidden(o, P, d) for d in around(np.array(at) - o["tri"].mean((0, 1)), .012, 4)], 0)
        light = light + e[:, None] * np.array(color)
    out = light * pick(maps["color"]) * o["paint"] / MEAN + (o["shine"] * pick(maps["light"]) if "light" in maps else 0)

    def shrink(t):
        a = np.zeros((h, w, t.shape[1]), "f4")
        a[ys, xs] = t
        return cv2.resize(a, (w // fine, h // fine), interpolation=cv2.INTER_AREA).reshape(h // fine, w // fine, -1)

    cover = shrink(np.ones((len(i), 1), "f4"))
    out, r, n = (shrink(t) / np.maximum(cover, 1e-4) for t in (out, r[:, None], n))
    return np.s_[y0:y1, x0:x1], cover, out, r[..., 0], unit(n)
