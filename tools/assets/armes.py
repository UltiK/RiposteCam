"""Modèle du pistolet et matières des armes.

Usage : python -I tools/assets/armes.py <dossier du modèle « Service Pistol » de Poly Haven, gltf 2k> <game/assets/armes>
Demande numpy, pillow, scipy et trimesh. Le modèle : https://polyhaven.com/a/service_pistol (CC0).
  pistolet.glb                       le pistolet seul, canon vers +Z, origine à la poignée
  pistolet_{color,normal,orm}.jpg    ses matières
  acier_*.jpg, bois_*.jpg, polymere_*.jpg   matières qui se répètent, pour les fusils (créées ici)
"""
import sys
from pathlib import Path

import numpy as np
import trimesh
from PIL import Image
from scipy.ndimage import gaussian_filter

SIDE = 512
PARTS = {"service_pistol_pistol_a": (0, 0, 0), "service_pistol_slide_a": (0, 0, 0), "service_pistol_magazine_loaded": (.1, 0, 0),
         "service_pistol_hammer_a": (0, 0, 0), "service_pistol_trigger_a": (0, 0, 0)}
SHIFT = (-.006, 0, 0)       # la paume tombe au même endroit que pour les autres armes


def pistol(src, dst):
    scene = trimesh.load(next(src.glob("*.gltf")))
    v, n, uv, f = [], [], [], []
    for name, by in PARTS.items():
        T, g = scene.graph[name]
        m = scene.geometry[g]
        if name.endswith("loaded"):      # les cartouches, dans la poignée, ne se voient pas : on garde le chargeur
            bare = trimesh.Trimesh(m.vertices, m.faces, process=False)
            _, ids = np.unique(np.round(m.vertices, 6), axis=0, return_inverse=True)
            from scipy.sparse import coo_matrix
            from scipy.sparse.csgraph import connected_components
            e = ids.ravel()[bare.edges]
            part = connected_components(coo_matrix((np.ones(len(e)), e.T), shape=(ids.max() + 1,) * 2))[1][ids.ravel()]
            big = max(range(part.max() + 1), key=lambda k: np.prod(np.ptp(m.vertices[part == k], axis=0)))
            faces = m.faces[(part == big)[m.faces[:, 0]]]
        else:
            faces = m.faces
        base = sum(len(a) for a in v)
        p = trimesh.transform_points(m.vertices, T) + by + np.array(SHIFT)
        q = m.vertex_normals @ T[:3, :3].T
        turn = lambda a: np.stack([-a[:, 2], a[:, 1], a[:, 0]], 1)      # canon de +X vers +Z
        v.append(turn(p)); n.append(turn(q)); uv.append(m.visual.uv); f.append(faces + base)
    out = trimesh.Trimesh(np.vstack(v), np.vstack(f), vertex_normals=np.vstack(n), process=False,
                          visual=trimesh.visual.TextureVisuals(uv=np.vstack(uv), material=trimesh.visual.material.PBRMaterial()))
    out.remove_unreferenced_vertices()
    (dst / "pistolet.glb").write_bytes(trimesh.exchange.gltf.export_glb(out.scene(), include_normals=True))
    print("pistolet", len(out.faces), "triangles", out.bounds.round(3).tolist())
    for theirs, ours in (("diff", "color"), ("nor_gl", "normal"), ("arm", "orm")):
        im = Image.open(next((src / "textures").glob(f"*_{theirs}_*.jpg"))).convert("RGB")
        im.resize((1024, 1024), Image.LANCZOS).save(dst / f"pistolet_{ours}.jpg", quality=90, subsampling=0)


def noise(rng, *sigma):
    """Bruit qui se raccorde sur ses bords, entre -1 et 1 environ."""
    a = gaussian_filter(rng.standard_normal((SIDE, SIDE)), sigma, mode="wrap")
    return a / a.std() / 2


def write(dst, name, color, height, rough, metal, bump):
    dx, dy = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * bump, (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * bump
    n = np.stack([-dx, dy, np.ones_like(dx)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    one = np.ones((SIDE, SIDE))
    for kind, a in (("color", color), ("normal", n / 2 + .5), ("orm", np.stack([one, rough * one, metal * one], -1))):
        Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).save(dst / f"{name}_{kind}.jpg", quality=90, subsampling=0)


def main(src, dst):
    dst.mkdir(parents=True, exist_ok=True)
    pistol(src, dst)
    rng = np.random.default_rng(4)
    grey = lambda v: np.repeat(v[..., None], 3, -1)
    # Acier bronzé : usé par endroits, rayures fines.
    wear, scratch = noise(rng, 30, 30), np.clip(noise(rng, .6, 26) - .9, 0, 1)
    write(dst, "acier", grey(.44 + .04 * wear + .12 * scratch) * (.97, 1, 1.04), noise(rng, .8, .8) + scratch, .36 + .07 * wear - .08 * scratch, .9, .10)
    # Polymère : grain serré.
    grain = noise(rng, 1.4, 1.4)
    write(dst, "polymere", grey(.13 + .008 * noise(rng, 40, 40)), grain, .72 + .04 * grain, 0, .55)
    # Bois verni : veines allongées.
    y, x = np.mgrid[:SIDE, :SIDE] / SIDE
    warp = .035 * noise(rng, 22, 90)
    rings = .5 + .5 * np.sin(2 * np.pi * (y * 9 + warp * 22))
    fibre = noise(rng, .7, 34)
    k = np.clip(.45 + .35 * (rings - .5) + .22 * fibre + .12 * noise(rng, 40, 60), 0, 1)[..., None]
    write(dst, "bois", (1 - k) * (.20, .085, .035) + k * (.47, .235, .105), fibre * .6 + rings * .3, .42 + .08 * (1 - rings), 0, .25)


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]))
