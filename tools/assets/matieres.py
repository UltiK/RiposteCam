"""Matières et maillages fins des personnages, d'après les originaux Microsoft Rocketbox.

Usage : godot --headless --path game --script ../tools/assets/finesse.gd -- sortir <travail>
        python tools/assets/matieres.py <microsoft-rocketbox> <travail> [personnage...]
        godot --headless --path game --script ../tools/assets/finesse.gd -- rentrer <travail>
Demande numpy, pillow, scipy, trimesh et embreex. Pour chaque personnage, dans game/assets/personnages/<nom>/ :
  body_color.jpg, head_color.jpg    couleurs, à la finesse d'origine
  body_normal.jpg, head_normal.jpg  relief
  body_matter.jpg, head_matter.jpg  rouge : rugosité ; vert : part de peau ; bleu : ciel visible depuis ce point (creux, plis, dessous du menton)
et, dans <travail>/<nom>_fin.json, le maillage aux contours arrondis.
"""
import json
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import distance_transform_edt, gaussian_filter

from build_assets import PASSERS, PEOPLE, source

OUT = Path(__file__).resolve().parents[2] / "game" / "assets" / "personnages"
SIDE = 1024                 # cartes de matière
FINE, PASSER = 2048, 1024   # couleurs ; les passants restent à plus de 7 m
EYE = (.264, .930, .072)    # l'œil dans la carte de la tête : centre, rayon
TEETH = (0, .62, .22, 1)    # bouche
RAYS, REACH = 48, .30       # par point ; m, au-delà rien ne cache le ciel
EDGE = 17                   # degrés entre deux normales : au-delà, l'arête est coupée et arrondie
SHORT = .004                # m : plus courte, elle reste


# --- lecture ------------------------------------------------------------------------

def load(work, name):
    d = json.load(open(work / f"{name}.json"))
    for p in d["parts"]:
        for k, n in (("v", 3), ("n", 3), ("rest", 3), ("uv", 2)):
            p[k] = np.array(p[k], "f8").reshape(-1, n)
        c = len(p["b"]) // len(p["v"])
        p["b"], p["w"] = np.array(p["b"]).reshape(-1, c), np.array(p["w"], "f8").reshape(-1, c)
        p["i"] = np.array(p["i"]).reshape(-1, 3)
    return d


def texture(src, name, kind):
    return Image.open(next((src / "Assets/Avatars" / source(name) / "Textures").glob(f"*_{kind}.tga"))).convert("RGB")


# --- maillage -----------------------------------------------------------------------

def welded(p):
    """Même numéro pour les sommets au même endroit, et leur normale commune : sans elle, les coutures s'ouvriraient."""
    _, ids = np.unique(np.round(p["v"], 5), axis=0, return_inverse=True)
    ids = ids.ravel()
    n = np.zeros((ids.max() + 1, 3))
    np.add.at(n, ids, p["n"])
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
    return ids, n[ids]


def rounder(p):
    """Coupe les arêtes vives et pousse leur milieu sur la surface courbe que disent les normales."""
    ids, soft = welded(p)
    tri = p["i"]
    e = np.sort(ids[tri[:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2)], axis=1)
    pairs = tri[:, [0, 1, 1, 2, 2, 0]].reshape(-1, 2)
    turn = np.degrees(np.arccos(np.clip((soft[pairs[:, 0]] * soft[pairs[:, 1]]).sum(1), -1, 1)))
    far = np.linalg.norm(p["v"][pairs[:, 0]] - p["v"][pairs[:, 1]], axis=1)
    cut = ((turn > EDGE) & (turn < 100) & (far > SHORT)).reshape(-1, 3)
    if not cut.any():
        return p, False
    # Un nouveau sommet par arête et par couple de sommets d'origine (de part et d'autre d'une couture, deux sommets au même endroit).
    key = np.sort(pairs, axis=1)
    uniq, inv = np.unique(key, axis=0, return_inverse=True)
    inv = inv.ravel().reshape(-1, 3)
    used = np.zeros(len(uniq), bool)
    used[inv[cut]] = True
    new = np.cumsum(used) - 1 + len(p["v"])
    a, b = uniq[used].T
    mid = (p["v"][a] + p["v"][b]) / 2
    pa = mid - ((mid - p["v"][a]) * soft[a]).sum(1, keepdims=True) * soft[a]
    pb = mid - ((mid - p["v"][b]) * soft[b]).sum(1, keepdims=True) * soft[b]
    push = .55 * ((pa + pb) / 2 - mid)
    limit = .18 * np.linalg.norm(p["v"][a] - p["v"][b], axis=1, keepdims=True)
    size = np.linalg.norm(push, axis=1, keepdims=True)
    push *= np.minimum(1, limit / np.maximum(size, 1e-9))
    q = {"name": p["name"]}
    q["v"] = np.vstack([p["v"], mid + push])
    q["rest"] = np.vstack([p["rest"], (p["rest"][a] + p["rest"][b]) / 2 + push @ p["spin"]])
    n = p["n"][a] + p["n"][b]
    q["n"] = np.vstack([p["n"], n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)])
    q["uv"] = np.vstack([p["uv"], (p["uv"][a] + p["uv"][b]) / 2])
    q["spin"] = p["spin"]
    c = p["b"].shape[1]
    bones = np.zeros((len(a), c), int)
    weights = np.zeros((len(a), c))
    for k in range(len(a)):
        w = {}
        for o in (a[k], b[k]):
            for bone, x in zip(p["b"][o], p["w"][o]):
                w[bone] = w.get(bone, 0) + x / 2
        top = sorted(w.items(), key=lambda t: -t[1])[:c]
        s = sum(x for _, x in top)
        for j, (bone, x) in enumerate(top):
            bones[k, j], weights[k, j] = bone, x / s
    q["b"], q["w"] = np.vstack([p["b"], bones]), np.vstack([p["w"], weights])
    out = []
    for t, c3, ed in zip(tri, cut, inv):
        m = [new[ed[j]] if c3[j] else -1 for j in range(3)]
        count = c3.sum()
        if count == 0:
            out.append(t)
        elif count == 3:
            out += [(t[0], m[0], m[2]), (m[0], t[1], m[1]), (m[2], m[1], t[2]), (m[0], m[1], m[2])]
        elif count == 1:
            j = int(np.argmax(c3))
            x, y, z = t[j], t[(j + 1) % 3], t[(j + 2) % 3]
            out += [(x, m[j], z), (m[j], y, z)]
        else:
            j = int(np.argmin(c3))      # arête entière x-y ; z en face
            x, y, z = t[j], t[(j + 1) % 3], t[(j + 2) % 3]
            yz, zx = m[(j + 1) % 3], m[(j + 2) % 3]
            out += [(yz, z, zx), (x, y, yz), (x, yz, zx)]
    q["i"] = np.array(out)
    return q, True


def finer(d, passes):
    parts = []
    for p in d["parts"]:
        A = p["v"] - p["v"].mean(0)      # rotation du modèle vers le corps debout
        p["spin"] = np.linalg.lstsq(A, p["rest"] - p["rest"].mean(0), rcond=None)[0]
        if p["name"] != "opacity":
            for _ in range(passes):
                p, more = rounder(p)
                if not more:
                    break
        parts.append(p)
    return parts


# --- cartes -------------------------------------------------------------------------

def raster(p, side):
    """Pour chaque point de la carte : place et normale au repos, os principal ; et là où il y a quelque chose."""
    pos, nor = np.zeros((side, side, 3)), np.zeros((side, side, 3))
    bone, seen = np.full((side, side), -1), np.zeros((side, side), bool)
    main = p["b"][np.arange(len(p["b"])), p["w"].argmax(1)]
    uv = p["uv"] * side - .5
    n = p["n"] @ p["spin"]
    for t in p["i"]:
        a, b, c = uv[t]
        lo, hi = np.floor(np.minimum(np.minimum(a, b), c)).astype(int), np.ceil(np.maximum(np.maximum(a, b), c)).astype(int)
        lo, hi = np.maximum(lo, 0), np.minimum(hi, side - 1)
        if (hi < lo).any():
            continue
        x, y = np.meshgrid(np.arange(lo[0], hi[0] + 1), np.arange(lo[1], hi[1] + 1))
        area = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
        if abs(area) < 1e-9:
            continue
        v = ((x - a[0]) * (c[1] - a[1]) - (y - a[1]) * (c[0] - a[0])) / area
        w = ((b[0] - a[0]) * (y - a[1]) - (b[1] - a[1]) * (x - a[0])) / area
        u = 1 - v - w
        ok = (u > -.02) & (v > -.02) & (w > -.02)
        X, Y = x[ok], y[ok]
        k = np.stack([u[ok], v[ok], w[ok]], 1)
        pos[Y, X] = k @ p["rest"][t]
        nor[Y, X] = k @ n[t]
        bone[Y, X] = main[t[0]]
        seen[Y, X] = True
    nor /= np.maximum(np.linalg.norm(nor, axis=2, keepdims=True), 1e-9)
    return pos, nor, bone, seen


def spread(img, seen):
    """Prolonge la carte hors des îlots : les niveaux réduits n'y prennent pas de noir."""
    at = distance_transform_edt(~seen, return_distances=False, return_indices=True)
    return img[tuple(at)]


def openness(scene, pos, nor, seen):
    P, N = pos[seen], nor[seen]
    rng = np.random.default_rng(1)
    i = np.arange(RAYS) + .5
    r, th = np.sqrt(i / RAYS), np.pi * (1 + 5 ** .5) * i
    local = np.stack([r * np.cos(th), r * np.sin(th), np.sqrt(1 - i / RAYS)], 1)
    up = np.where(np.abs(N[:, 1:2]) < .9, (0, 1, 0), (1, 0, 0))
    T = np.cross(up, N)
    T /= np.linalg.norm(T, axis=1, keepdims=True)
    B = np.cross(N, T)
    spin = rng.random(len(P)) * 2 * np.pi
    open_ = np.zeros(len(P))
    for d in local:
        x, y = d[0] * np.cos(spin) - d[1] * np.sin(spin), d[0] * np.sin(spin) + d[1] * np.cos(spin)
        D = T * x[:, None] + B * y[:, None] + N * d[2]
        t = scene.run((P + N * .002).astype("f4"), D.astype("f4"), dists=np.full(len(P), REACH, "f4"), query="DISTANCE")
        open_ += np.where(t < REACH, (t / REACH) ** .5, 1)      # un obstacle lointain cache moins
    out = np.ones(seen.shape)
    out[seen] = open_ / RAYS
    return gaussian_filter(spread(out, seen), 1.2)


def lab(img):
    c = np.asarray(img.convert("LAB"), "f4")
    return np.stack([c[..., 0] / 2.55, c[..., 1].astype("f4"), c[..., 2]], -1)


def centred(img):      # PIL code a et b en octets signés
    a = np.asarray(img.convert("LAB")).astype(np.int16)
    a[..., 1:] = np.where(a[..., 1:] > 127, a[..., 1:] - 256, a[..., 1:])
    r = a.astype("f4")
    r[..., 0] /= 2.55
    return r


def disc(side, x, y, r, soft=.15):
    Y, X = np.mgrid[:side, :side] / side
    return np.clip((1 - np.hypot(X - x, Y - y) / r) / soft, 0, 1)


def matter(name, d, src):
    from embreex import rtcore_scene
    from embreex.mesh_construction import TriangleMesh
    scene = rtcore_scene.EmbreeScene()
    for p in d["parts"]:
        if p["name"] != "opacity":
            TriangleMesh(scene, p["rest"].astype("f4")[p["i"]])
    kinds = [p["name"] for p in d["parts"] if p["name"] != "opacity"]
    tex = {f"{k}_{what}": texture(src, name, f"{k}_{what}") for k in kinds for what in ("color", "specular")}
    head = centred(tex["head_color"].resize((SIDE, SIDE), Image.LANCZOS))
    y0, y1, x0, x1 = (int(SIDE * v) for v in (.33, .46, .40, .60))      # joues et nez
    face = np.median(head[y0:y1, x0:x1].reshape(-1, 3), 0)
    out = {}
    for p in d["parts"]:
        kind = p["name"]
        if kind == "opacity":
            continue
        pos, nor, bone, seen = raster(p, SIDE)
        col = head if kind == "head" else centred(tex[kind + "_color"].resize((SIDE, SIDE), Image.LANCZOS))
        spec = np.asarray(tex[kind + "_specular"].resize((SIDE, SIDE), Image.LANCZOS).convert("L"), "f4") / 255
        names = [d["bones"][i] for i in range(len(d["bones"]))]
        has = lambda *w: np.isin(bone, [i for i, n in enumerate(names) if any(x in n for x in w)])
        hands, bare, feet = has("Hand", "Finger"), has("Forearm", "UpperArm", "Calf", "Neck", "Clavicle", "Thigh", "Spine2"), has("Foot", "Toe")
        off = np.hypot(col[..., 1] - face[1], col[..., 2] - face[2])
        dim = np.abs(col[..., 0] - face[0])
        if kind == "head":
            skin = np.clip((17 - off) / 6, 0, 1) * np.clip((col[..., 0] - .45 * face[0]) / 10, 0, 1)
        else:
            grain = gaussian_filter(np.abs(col[..., 0] - gaussian_filter(col[..., 0], 2)), 4)      # la peau est unie, le tissu tramé
            smooth = np.clip((2.6 - grain) / 1.2, 0, 1)
            hue = np.abs(np.degrees(np.arctan2(col[..., 2], col[..., 1]) - np.arctan2(face[2], face[1])))
            alike = np.clip((13 - off) / 5, 0, 1) * np.clip((28 - dim) / 10, 0, 1) * np.clip((18 - hue) / 6, 0, 1)
            skin = np.where(hands, np.clip((22 - off) / 6, 0, 1), np.where(bare, alike * smooth, 0))
        skin = gaussian_filter(spread(skin, seen), 1.5)
        s = spec / max(np.percentile(spec[seen], 97), .02)
        if kind == "head":
            rough = skin * np.clip(.58 - .14 * s, .36, .62) + (1 - skin) * np.clip(.66 - .10 * s, .5, .7)
            eye = disc(SIDE, *EYE)
            Y, X = np.mgrid[:SIDE, :SIDE] / SIDE
            mouth = (X > TEETH[0]) & (X < TEETH[2]) & (Y > TEETH[1]) & (Y < TEETH[3])
            rough = np.where(mouth, .3, rough) * (1 - eye) + .06 * eye
            skin = np.where(mouth, 0, skin) * (1 - eye)
        else:
            cloth = np.clip(.92 - .9 * spec, .55, .95)
            cloth = np.where(feet, np.clip(.62 - .5 * spec, .35, .7), cloth)
            cloth = np.where(spec > .45, .28, cloth)                                     # boutons, boucles, fermetures
            rough = skin * np.clip(.56 - .10 * s, .38, .6) + (1 - skin) * cloth
        ao = openness(scene, pos, nor, seen)
        if kind == "head":
            ao = ao * (1 - disc(SIDE, *EYE)) + .85 * disc(SIDE, *EYE)
        out[kind] = np.stack([spread(rough, seen), skin, ao], -1)
        out[kind + "_seen"] = seen
    return out, tex


def save(img, path, quality):
    img.save(path, quality=quality, subsampling=0 if "matter" in path.name or "normal" in path.name else 1, optimize=True)


def one(src, work, name):
    d = load(work, name)
    passer = name in PASSERS
    d["parts"] = finer(d, 1 if passer else 2)
    maps, tex = matter(name, d, src)
    big = PASSER if passer else FINE
    dst = OUT / name
    for kind in [k[:-6] for k in tex if k.endswith("_color")]:
        side = big if kind != "head" or not passer else 512
        save(tex[kind + "_color"].resize((side, side), Image.LANCZOS), dst / f"{kind}_color.jpg", 87)
        side = min(side, 1024)
        save(texture(src, name, kind + "_normal").resize((side, side), Image.LANCZOS), dst / f"{kind}_normal.jpg", 90)
        m = Image.fromarray((np.clip(maps[kind], 0, 1) * 255).astype(np.uint8))
        save(m.resize((512, 512), Image.LANCZOS) if passer else m, dst / f"{kind}_matter.jpg", 88)
    fine = [{"name": p["name"], **{k: np.round(p[k], 5).ravel().tolist() for k in ("v", "n", "rest", "uv", "w")}, "b": p["b"].ravel().tolist(), "i": p["i"].ravel().tolist()} for p in d["parts"]]
    json.dump({"parts": fine}, open(work / f"{name}_fin.json", "w"))
    return name, [len(p["i"]) for p in d["parts"]], f"peau du corps {maps['body'][..., 1][maps['body_seen']].mean():.2f}"


if __name__ == "__main__":
    src, work = Path(sys.argv[1]), Path(sys.argv[2])
    names = sys.argv[3:] or PEOPLE + PASSERS
    with ProcessPoolExecutor(3) as pool:
        for r in pool.map(one, [src] * len(names), [work] * len(names), names):
            print(*r, flush=True)
