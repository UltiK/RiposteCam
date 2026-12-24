"""Fabrique les décors photographiques du stand à partir de panoramas HDR libres (Poly Haven, CC0).

Usage : python tools/assets/decors.py <dossier de travail> [lieu...]
Le dossier de travail garde les téléchargements (environ 4 Go) et les calculs intermédiaires. Demande numpy, scipy, opencv,
onnxruntime, OpenEXR et pillow ; compter 10 minutes de processeur. Le résultat est versionné : à relancer seulement pour changer un décor.

Pour chaque lieu, dans game/assets/decors/<lieu>/ :
  photo.jpg      la photo, éclairement lissé retiré : la lampe torche y retrouve les matières, même dans le noir
  lumiere.exr    cet éclairement (rouge) et la clarté moyenne de la matière (vert) ; photo x lumière = scène d'origine ;
                 vitres éclairées par le jeu (bleu)
  relief.exr     distance de chaque point à l'œil, en mètres, calée sur un sol horizontal
  normales.png   orientation des surfaces
  ciel.exr       panorama entier, réduit, pour éclairer les personnages
  lieu.json      hauteur de l'œil et couleur de la lumière
"""
import json
import os
import sys
import urllib.request
from pathlib import Path

os.environ["OPENCV_IO_MAX_IMAGE_PIXELS"] = "4000000000"
import cv2
import numpy as np
import OpenEXR
from scipy.ndimage import gaussian_filter, median_filter

import objets

OUT = Path(__file__).resolve().parents[2] / "game" / "assets" / "decors"
HDRI = "https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/16k%2B/{}.hdr"
THINGS = "https://dl.polyhaven.org/file/ph-assets/Models/"
MODELS = {"m3d.onnx": "https://huggingface.co/onnx-community/metric3d-vit-large/resolve/main/onnx/model.onnx",     # CC0
          "lama.onnx": "https://huggingface.co/Carve/LaMa-ONNX/resolve/main/lama_fp32.onnx"}                       # Apache-2.0
HALF, TOP = 65, 45                         # recadrage de travail, en degrés autour du cap
LON, LAT = (-52, 52), (-38, 32)            # étendue du décor
PHOTO, RELIEF, LIGHT = 45.5, 16, 6         # pixels par degré
AMAX = 4.0                                 # photo.jpg code 0 à AMAX fois l'éclairement lissé


def box(a, b, c, d):
    return [[a, c], [b, c], [b, d], [a, d]]


# Vitres de la boîte de nuit, relevées sur la photo : coins en degrés.
GLASS = [
    [(-14.8, 4.61), (-11.34, 4.61), (-11.34, 2.06), (-14.8, 2.06)],
    [(-14.8, 1.89), (-11.25, 1.89), (-11.25, -4.62), (-12.82, -4.62), (-12.94, -2.45), (-14.8, -2.45)],
    [(-10.69, 1.52), (-8.04, 1.52), (-8.04, -4.57), (-10.69, -4.57)], [(-7.45, 1.91), (-1.16, 1.91), (-1.16, -4.67), (-7.45, -4.67)],
    [(-0.11, 4.58), (1.55, 4.58), (1.55, 2.06), (-0.11, 2.06)], [(-0.11, 1.89), (1.56, 1.89), (1.56, -4.62), (-0.11, -4.62)],
    [(1.73, 4.58), (5.03, 4.58), (5.03, 2.06), (1.73, 2.06)], [(2.12, 1.52), (4.69, 1.52), (4.69, -4.45), (2.12, -4.45)],
    [(5.23, 4.55), (6.84, 4.55), (6.84, 2.06), (5.23, 2.06)], [(5.23, 1.86), (6.84, 1.86), (6.84, -4.57), (5.23, -4.57)],
    [(-37.15, 3.4), (-35.72, 3.46), (-35.72, 1.98), (-37.15, 1.91)], [(-37.15, 1.47), (-35.53, 1.54), (-35.53, -2.79), (-37.15, -2.79)],
    [(-34.09, 3.57), (-32.03, 3.68), (-32.03, 2.08), (-34.09, 2.03)], [(-31.58, 3.72), (-29.51, 3.79), (-29.51, 2.13), (-31.58, 2.08)],
    [(-33.99, 1.27), (-32.73, 1.32), (-32.73, -2.79), (-33.99, -2.79)],
    [(-32.42, 1.32), (-31.22, 1.35), (-31.22, -1.1), (-32.25, -2.45), (-32.42, -2.79)],
    [(-30.88, 1.37), (-29.56, 1.38), (-29.56, -1.44), (-30.56, -1.44), (-30.88, -0.76)],
    [(-29.16, 4.11), (-23.31, 4.36), (-23.31, 1.86), (-29.16, 1.86)],
    [(-29.16, 1.74), (-23.21, 1.79), (-23.21, -2.96), (-24.81, -2.96), (-24.81, -4.35), (-25.32, -4.35), (-25.57, -2.37), (-29.04, -2.11),
     (-29.16, -1.44)],
    [(-22.85, 4.06), (-20.16, 4.11), (-20.16, 2.3), (-22.85, 2.25)], [(-19.67, 4.16), (-16.92, 4.21), (-16.92, 2.35), (-19.67, 2.31)],
    [(-23.11, 1.79), (-16.58, 1.86), (-16.58, -4.57), (-22.41, -4.41), (-22.48, -2.96), (-23.11, -2.96)],
    [(8.95, 4.13), (12.07, 4.08), (12.07, 2.26), (8.95, 2.36)], [(12.6, 4.06), (15.6, 3.93), (15.6, 2.21), (12.6, 2.28)],
    [(8.95, 1.49), (10.44, 1.49), (10.44, -4.46), (8.95, -4.48)], [(10.75, 1.48), (12.18, 1.48), (12.18, -4.42), (10.75, -4.46)],
    [(12.49, 1.48), (13.86, 1.44), (13.86, -4.37), (12.49, -4.42)], [(14.19, 1.44), (15.55, 1.42), (15.55, -4.26), (14.19, -4.37)],
    [(16.08, 4.22), (22.03, 3.95), (22.03, 1.77), (16.08, 1.86)],
    [(16.08, 1.68), (22.05, 1.59), (22.05, -2.94), (21.46, -3.52), (20.64, -4.11), (16.08, -4.24)],
    [(22.41, 3.93), (24.3, 3.84), (24.3, 1.7), (22.41, 1.77)], [(22.62, 1.27), (24.26, 1.22), (24.26, -2.94), (22.62, -3.01)],
    [(24.87, 3.55), (27.29, 3.42), (27.29, 1.84), (24.87, 1.93)], [(24.68, 1.55), (27.45, 1.48), (27.45, -2.9), (24.68, -2.94)],
    [(28.68, 3.27), (30.71, 3.16), (30.71, 1.73), (28.68, 1.79)], [(28.53, 1.53), (30.89, 1.44), (30.89, -3.34), (29.98, -2.97), (28.53, -2.9)],
    [(31.02, 3.38), (32.29, 3.29), (32.29, 1.46), (31.02, 1.49)], [(31.13, 1.11), (32.21, 1.07), (32.21, -3.41), (31.13, -3.34)],
    [(32.54, 3.22), (35.47, 3.03), (35.47, 1.35), (32.54, 1.44)], [(32.54, 1.31), (35.47, 1.24), (35.47, -2.97), (32.54, -3.23)],
    [(35.66, 2.79), (37.82, 2.59), (37.82, 1.4), (35.66, 1.48)], [(35.62, 1.2), (37.89, 1.11), (37.89, -2.06), (36.75, -2.79), (35.62, -2.97)]]

# eye : hauteur de prise de vue, déduite d'objets de taille connue (voitures, panneaux, passants).
# heading : cap du recadrage ; turn : décalage du centre de l'image finale ; erase : zones à effacer, en degrés.
# tint : couleur de la lumière ; keep : part de cette couleur gardée à l'affichage (l'œil s'y habitue en partie).
# floor : sol à aplanir même là où la mesure hésite. night : (cap, hauteur, facteur) qui éteignent la lumière du jour ; dark : ouvertures à noircir ;
# sky : ciel, sans relief. mute : part de couleur retirée. paint : (zone, zone dont elle prend la couleur, facteur) ; even : (zone, zone dont elle
# prend la clarté et la couleur, en gardant ses détails) ; glass : vitres à refaire ;
# club : celles que le jeu éclaire de l'intérieur, entre deux caps, les autres sont éteintes ; door : porte ouverte sur un couloir.
# objects : objets ajoutés (modèle, (x, z) dans le jeu, réglages de objets.put) ; lamps : (place, puissance, couleur) des lampes qui les
# éclairent, ambient : (force, couleur) de la lumière diffuse, dans les unités de lumiere.exr.
PLACES = {
    "ruelle": dict(hdri="cobblestone_street_night_24k", heading=-22, turn=2, eye=1.40, expo=.8, tint=(1.26, .98, .52), keep=.6,
                   erase=[[box(-54, -47.6, 15.2, 21)]], sky=[[6.4, 10], [7.0, 12.5], [6.0, 20], [2.5, 33], [12.2, 33], [11.4, 20], [11.2, 10.4]],
                   floor=[[-25, -17], [-11.5, -8.4], [-4.1, -4.8], [-1.4, -4.4], [3, -3.0], [6.5, -2.6], [10.1, -2.6], [11, -3.8], [13.2, -8.4],
                          [15.5, -15.6], [32, -21], [32, -39], [-25, -39]]),
    "parking": dict(hdri="parking_garage_16k", heading=195, turn=0, eye=1.05, expo=2.0, tint=(1.05, 1.02, .80), erase=[],
                    night=[(-60, 0, .03), (-44, 4, .06), (-36, 0, .22), (-27, 0, .62), (-14, 0, 1), (0, 0, 1.05), (10, 0, 1), (20, 0, .8),
                           (27, 0, .42), (34, 2, .12), (45, 4, .03), (60, 0, .02), (0, -30, .9), (0, 30, .9), (-40, -25, .4), (40, -25, .3)],
                    dark=[box(-54, -25.6, 4.05, 7.9), box(-21, -16.6, 3.2, 4.45), box(25.9, 54, -.4, 8.5)]),
    "gare": dict(hdri="hamburg_hbf_16k", heading=180, turn=-4, eye=1.37, expo=.45, tint=(1.02, 1.0, .93), erase=[
        # voyageurs figés, puis enseignes et marques
        [[[8.62, -2.75], [6.95, -2.6], [6.95, .35], [8.2, .5], [8.5, 1.4], [9.0, 2.0], [10.2, 2.0], [10.8, .9], [11.6, .0], [12.0, -3.0],
          [13.2, -5], [13.4, -7.8], [8.62, -7.9]]],
        [[[.2, -1], [1.6, .9], [2.8, .9], [3.4, .6], [5.05, .2], [5.15, -4.45], [.1, -4.45]]],
        [box(-3.3, 1.05, -2.7, 1.0)], [box(-18.2, -16.4, -1.9, .6)], [box(-13.2, -11.4, -1.9, .3)], [box(-20.0, -18.6, -2.1, .0)],
        [box(-17.6, -10.2, 5.75, 7.55)], [box(-3.9, 1.7, 6.5, 7.75)],
        [[[4.95, 7.05], [6.52, 7.05], [6.62, 6.0], [14.5, 6.0], [14.5, 8.0], [4.95, 8.0]]],
        [box(17.3, 26.0, 6.15, 7.95)], [box(29.2, 34.8, 5.55, 7.6)], [box(1.6, 18.4, 12.7, 16.1)], [box(-25.9, -23.7, -.1, 1.1)],
        [box(-27.5, -21.6, 5.35, 7.0)], [box(-35.4, -33.0, .5, 2.0)], [box(-14.8, -11.7, 4.3, 5.0)], [box(-53, -42.6, 13.6, 17.4)]]),
    # Restaurant à l'heure bleue : enseigne et affiches effacées, convives cachés derrière des vitres dépolies, ciel de pleine nuit.
    "boite": dict(hdri="golden_bay_16k", heading=-6, turn=2, eye=1.95, expo=.6, tint=(1.7, .82, .48), keep=.8, mute=.3,
                  erase=[[box(-14.2, -11.85, -1.9, 1.15)], [box(-14.95, -11.55, 2.3, 4.5)], [box(20.1, 20.95, -6.3, -5.7)]],
                  paint=[(box(-11.2, -.18, 2.08, 4.72), box(-.95, -.35, -3, 1), .3),
                         (box(19.75, 21.45, -7.2, -6.5), box(20.9, 21.3, -6.95, -6.75), 1)],
                  even=[([[-4.92, 9.24], [3, 9.12], [8.6, 8.86], [8.6, 7.98], [3, 8.3], [-4.92, 8.48]], [[9, 8.7], [13, 8.3], [13, 7.75], [9, 8.05]]),
                        (box(-16.3, -4.95, 4.78, 8), box(-19.9, -16.9, 4.85, 8)), (box(-4.95, 5, 4.75, 8.3), box(6, 13, 4.9, 7.6))],
                  glass=GLASS, club=(-15, 8), door=box(-10.95, -7.76, -4.93, 1.8),
                  floor=[[-52, -38], [-52, -12.5], [-46, -11.5], [-38.5, -12.0], [-36.6, -11.4], [-36.5, -8.5], [-37.4, -7.3], [-37.2, -6.4],
                         [-34.6, -5.9], [-25.4, -5.6], [-25.2, -5.1], [-16.1, -4.95], [-15.7, -5.1], [-13, -5.1], [-12.8, -4.95], [0, -4.9],
                         [8, -4.8], [16, -4.6], [19.5, -4.4], [19.6, -5.2], [18.3, -6.4], [18.2, -8.6], [22, -10], [24, -11], [30, -10.2], [36, -9],
                         [41, -9.2], [42, -18], [52, -20], [52, -38]],
                  night=[(-60, 26, .1), (0, 30, .12), (60, 26, .1), (-40, 13, .4), (0, 13, .4), (40, 13, .4), (-40, 3, 1), (0, 5, 1), (40, 3, 1),
                         (-30, -20, 1), (0, -20, 1), (30, -20, 1), (0, -60, 1), (180, -20, 1)],
                  lamps=[((8.1, 6.0, -9.5), 37, (2.8, .78, .19)), ((-14, 5.5, -1.3), 10, (2.8, .78, .22))], ambient=(.13, (1.5, .7, .55)),
                  objects=[("covered_car", (-4.9, -9.7), dict(turn=97, paint=2.5)),
                           ("utility_box_02", (3.9, -7.2), dict(turn=10, scale=(1.45, 1.72, 1.25))),
                           ("colonne", (-3.5, -6.6), dict(turn=-10, shine=1.4))]),
    # Hall d'aéroport : affiches et marques effacées.
    "hall": dict(hdri="rostock_laage_airport_16k", heading=-68, turn=0, eye=1.50, expo=.6, tint=(1.03, 1.0, .95), erase=[
        [[[1.7, 9.4], [1.7, 22.4], [8.0, 27.2], [8.0, 11.8]]], [[[8.6, 11.6], [8.6, 27.2], [18.2, 32.2], [18.2, 14.0]]],
        [[[19.6, 15.2], [19.6, 44], [35.4, 44], [35.4, 18.8]]], [[[40.7, 19.9], [40.7, 44], [61, 44], [61, 22.2]]],
        [box(19.6, 24.3, -2.3, 1.0)], [box(-38.6, -35.5, 11, 14.2)],
        [box(-19.55, -15.9, -.62, -.12)], [box(24.15, 25.1, -.85, .2)], [box(-35.6, -32.8, 9.95, 10.6)], [box(-29.1, -28.4, 9.9, 10.7)]]),
}


def fetch(url, path):
    if not path.exists():
        print("télécharge", url, flush=True)
        path.parent.mkdir(parents=True, exist_ok=True)
        req = urllib.request.Request(url, headers={"User-Agent": "asset-fetch/1.0"})
        with urllib.request.urlopen(req) as r, open(str(path) + ".part", "wb") as f:
            while chunk := r.read(1 << 20):
                f.write(chunk)
        os.rename(str(path) + ".part", path)
    return path


def session(path):
    import onnxruntime as ort
    return ort.InferenceSession(str(path), providers=["CPUExecutionProvider"])


def cached(path, make):
    if not path.exists():
        np.save(path, make())
    return np.load(path)


def save_exr(path, bgr):
    OpenEXR.File({"compression": OpenEXR.ZIP_COMPRESSION, "type": OpenEXR.scanlineimage},
                 {"RGB": np.ascontiguousarray(bgr[..., ::-1]).astype("f2")}).write(str(path))


def tone(x):
    """Courbe photographique (ACES), la même que dans le jeu."""
    return np.clip(x * (2.51 * x + .03) / (x * (2.43 * x + .59) + .14), 0, 1)


# --- panorama ---------------------------------------------------------------------------------------------------

def crop(path, p):
    """Recadrage autour du cap, et panorama réduit dont la première colonne est le centre de la vue."""
    im = cv2.imread(str(path), cv2.IMREAD_UNCHANGED)
    h, w = im.shape[:2]
    k = w / 360
    rows = slice(round((90 - TOP) * k), round((90 + TOP) * k))
    cols = np.arange(round((p["heading"] + 180 - HALF) * k), round((p["heading"] + 180 + HALF) * k)) % w
    out = np.minimum(im[rows][:, cols], 60000).astype(np.float16)
    small = cv2.resize(im, (512, 256), interpolation=cv2.INTER_AREA)
    small = np.roll(small, -round((p["heading"] + p["turn"] + 180) * 512 / 360), axis=1)
    return out, small


def erase(im, p, lama):
    """Efface des zones avec un réseau de retouche, sur une version compressée de la photo HDR."""
    im = im.astype(np.float32)
    H, W = im.shape[:2]
    k = W / (2 * HALF)
    enc = lambda x: (np.maximum(x, 0) / (np.maximum(x, 0) + 1)) ** (1 / 2.2)
    dec = lambda y: np.clip(y, 0, .9995) ** 2.2 / (1 - np.clip(y, 0, .9995) ** 2.2)
    for zone in p["erase"]:
        m = np.zeros((H, W), np.uint8)
        for poly in zone:
            cv2.fillPoly(m, [np.round([[(a + HALF) * k, (TOP - b) * k] for a, b in poly]).astype(np.int32)], 255)
        ys, xs = np.nonzero(m)
        n = int(max(512, 1.7 * max(np.ptp(ys), np.ptp(xs))))
        y0 = np.clip((ys.min() + ys.max()) // 2 - n // 2, 0, H - n)
        x0 = np.clip((xs.min() + xs.max()) // 2 - n // 2, 0, W - n)
        win = np.s_[y0:y0 + n, x0:x0 + n]
        a = enc(p["expo"] * im[win])
        small = cv2.resize(a, (512, 512), interpolation=cv2.INTER_AREA)[..., ::-1].transpose(2, 0, 1)[None].astype(np.float32)
        hole = (cv2.resize(m[win], (512, 512), interpolation=cv2.INTER_NEAREST) > 0).astype(np.float32)[None, None]
        o = lama.run(None, {"image": small, "mask": hole})[0][0].transpose(1, 2, 0)[..., ::-1]
        o = cv2.resize(np.ascontiguousarray(o / (255 if o.max() > 2 else 1)), (n, n), interpolation=cv2.INTER_CUBIC)
        f = cv2.GaussianBlur(cv2.dilate(m[win], np.ones((3, 3))).astype(np.float32) / 255, (0, 0), 1.2)[..., None]
        im[win] = dec(a * (1 - f) + np.clip(o, 0, 1) * f) / p["expo"]
    return im.astype(np.float16)


def frost(im, p, mirror):
    """Refait la façade : zones peintes d'une couleur unie, lueurs des anciennes enseignes retirées, vitres dépolies du club, où l'on ne voit
    plus que des taches de lumière, et vitres éteintes où la rue se reflète (mirror : la vue opposée, retournée)."""
    im = im.astype(np.float32)
    k = im.shape[1] / (2 * HALF)
    px = lambda poly: np.array([[(a + HALF) * k, (TOP - b) * k] for a, b in poly])

    def window(poly, grow=1):
        q = px(poly)
        (x0, y0), (x1, y1) = np.floor(q.min(0)).astype(int) - 3, np.ceil(q.max(0)).astype(int) + 4
        m = cv2.fillPoly(np.zeros((y1 - y0, x1 - x0), np.float32), [np.round(q - (x0, y0)).astype(np.int32)], 1)
        return np.s_[y0:y1, x0:x1], cv2.dilate(m, np.ones((grow, grow)))

    def smooth(a, m, s):
        blur = lambda t: cv2.GaussianBlur(t, (0, 0), s * k, borderType=cv2.BORDER_CONSTANT)
        return blur(a * m[..., None]) / np.maximum(blur(m), 1e-4)[..., None]

    def mean(poly):
        win, m = window(poly)
        return im[win][m > 0].mean(0)

    for zone, sample, dim in p["paint"]:
        win, m = window(zone)
        im[win][m > 0] = dim * mean(sample)
    for zone, sample in p["even"]:
        win, m = window(zone)
        m, a = cv2.GaussianBlur(m, (0, 0), .12 * k), im[win]
        im[win] = a * (1 - m[..., None] + m[..., None] * mean(sample) / smooth(a, m, .35))
    for pane in p["glass"]:
        win, m = window(pane, 3 if in_club(pane, p) else 7)
        a = im[win]
        soft = smooth(np.minimum(a, 8 * np.median(a[m > 0])), m, .45)
        if not in_club(pane, p):
            soft = .012 * soft + .07 * smooth(mirror[win].astype(np.float32), np.ones_like(m), .08) + (.022, .020, .026)
        m = cv2.GaussianBlur(m, (0, 0), .8)[..., None]
        im[win] = a * (1 - m) + soft * m
    lon, lat = np.meshgrid((np.arange(im.shape[1]) + .5) / k - HALF, TOP - (np.arange(im.shape[0]) + .5) / k)
    a, b = np.round(px(p["door"])).astype(int)[[0, 2]]
    hall = np.s_[b[1]:a[1], a[0]:b[0]]
    im[hall] = 3 * corridor(lon[hall], lat[hall], p)[2][..., None] * np.array(p["tint"], "f4")[::-1]
    return im.astype(np.float16)


def in_club(pane, p):
    return p["club"][0] < min(a for a, _ in pane) and max(a for a, _ in pane) < p["club"][1]


def corridor(lon, lat, p, wide=1.0, high=2.8, deep=6.0):
    """Couloir derrière la porte ouverte, de plain-pied, suivi rayon par rayon : distance à l'œil, normale, clarté."""
    x, y = np.array(p["door"], float).T
    a, b = np.radians(lon), np.radians(lat)
    v = np.stack([np.sin(a) * np.cos(b), np.sin(b), -np.cos(a) * np.cos(b)], -1)
    far = p["eye"] / np.tan(np.radians(-y.min()))
    mid = np.radians(x.mean())
    sides = [((0, 1, 0), -p["eye"], .30), ((0, -1, 0), p["eye"] - high, .22), ((1, 0, 0), far * np.sin(mid) - wide, .5),
             ((-1, 0, 0), -far * np.sin(mid) - wide, .5), ((0, 0, 1), -far * np.cos(mid) - deep, 1.5)]      # normale, position, clarté
    t = np.stack([np.where(v @ np.array(n, "f4") < -1e-4, at / np.minimum(v @ np.array(n, "f4"), -1e-4), np.inf) for n, at, _ in sides])
    i, r = t.argmin(0), t.min(0)
    y, inward = r * v[..., 1] + p["eye"], np.clip(-r * v[..., 2] - far * np.cos(mid), 0, deep) / deep
    shade = np.array([c for *_, c in sides])[i] * (.45 + .75 * inward)
    shade += 2.2 * np.exp(-((y - 2.35) / .05) ** 2) * ((i == 2) | (i == 3))                # tube lumineux le long des murs
    return r, np.array([n for n, *_ in sides], "f4")[i], shade.astype("f4")


def things(work, p):
    """Objets du lieu, posés dans le repère du jeu."""
    r = []
    for name, at, how in p.get("objects", []):
        if name != "colonne":
            for f in [f"gltf/2k/{name}/{name}{t}" for t in ("_2k.gltf", ".bin")] + \
                    [f"jpg/2k/{name}/{name}_{m}_2k.jpg" for m in ("diff", "arm", "nor_gl")]:
                fetch(THINGS + f, work / "objets" / name / f.split("/")[-1])
        r.append(objets.put(objets.column() if name == "colonne" else objets.model(work / "objets" / name, name), at, **how))
    return r


def lookup(im, lon, lat, interp=cv2.INTER_LINEAR):
    """Valeurs du recadrage de travail pour des directions en degrés."""
    k = im.shape[1] / (2 * HALF)
    return cv2.remap(im, ((lon + HALF) * k - .5).astype("f4"), ((TOP - lat) * k - .5).astype("f4"), interp, borderMode=cv2.BORDER_REPLICATE)


# --- relief -----------------------------------------------------------------------------------------------------

VIEW = (1120, 644)      # taille attendue par le réseau
VIEWS = [(47, 0, 0)] + [(20, x, y) for y in (-9, 9) for x in (-26, 0, 26)]      # demi-champ, cap, hauteur


def view_axes(yaw, pitch):
    a, b = np.radians((yaw, pitch))
    turn = np.array([[np.cos(a), 0, -np.sin(a)], [0, 1, 0], [np.sin(a), 0, np.cos(a)]])
    return turn @ np.array([[1, 0, 0], [0, np.cos(b), -np.sin(b)], [0, np.sin(b), np.cos(b)]])      # colonnes : axes de la vue


def measure(im, p, net):
    """Profondeur et normales d'une vue large et de six vues serrées. Canaux : profondeur (m), normale (repère du décor)."""
    W, H = VIEW
    out = []
    for half, yaw, pitch in VIEWS:
        f = W / 2 / np.tan(np.radians(half))
        x, y = np.meshgrid(np.arange(W) - W / 2 + .5, H / 2 - np.arange(H) - .5)
        axes = view_axes(yaw, pitch)
        d = np.stack([x, y, np.full_like(x, -f)], -1) @ axes.T
        lon, lat = np.degrees(np.arctan2(d[..., 0], -d[..., 2])), np.degrees(np.arctan2(d[..., 1], np.hypot(d[..., 0], d[..., 2])))
        # Vue large : la photo est plus fine que l'image demandée, on la lisse d'abord.
        src = cv2.GaussianBlur(im, (0, 0), .35 * im.shape[1] / (2 * HALF) / (f * np.pi / 180)) if half > 40 else im
        v = tone(p["expo"] * lookup(src, lon, lat)) ** (1 / 2.2)
        z, n = net.run(None, {"pixel_values": (255 * v[..., ::-1]).transpose(2, 0, 1)[None].astype("f4")})[:2]
        n = n[0].reshape(3, H, W).transpose(1, 2, 0) * (1, -1, -1)      # réseau : y vers le bas, z vers l'avant
        out.append(np.concatenate([(z[0].reshape(H, W) * f / 1000)[..., None], n @ axes.T], -1).astype("f4"))
    return np.stack(out)


def directions(k, turn=0):
    w, h = round((LON[1] - LON[0]) * k), round((LAT[1] - LAT[0]) * k)
    lon, lat = np.meshgrid(LON[0] + (np.arange(w) + .5) / k, LAT[1] - (np.arange(h) + .5) / k)
    a, b = np.radians(lon + turn), np.radians(lat)
    return lon + turn, lat, np.stack([np.sin(a) * np.cos(b), np.sin(b), -np.cos(a) * np.cos(b)], -1)


def nearest_fill(a):
    m = np.isnan(a).astype("u1")
    idx = cv2.distanceTransformWithLabels(m, cv2.DIST_L2, 3, labelType=cv2.DIST_LABEL_PIXEL)[1]
    lut = np.zeros(idx.max() + 1, "f4")
    lut[idx[m == 0]] = a[m == 0]
    return lut[idx]


def assemble(views, v):
    """Distance (log) et normales sur la grille du décor : la vue large donne l'ensemble, les vues serrées les détails."""
    W, H = VIEW
    base = total = weight = normal = None
    for (half, yaw, pitch), q in zip(VIEWS, views):
        f = W / 2 / np.tan(np.radians(half))
        c = v @ view_axes(yaw, pitch)
        z = -c[..., 2]
        u, w = W / 2 + f * c[..., 0] / z - .5, H / 2 - f * c[..., 1] / z - .5
        ok = (z > .05) & (u > 1) & (u < W - 2) & (w > 1) & (w < H - 2)
        u, w = (np.where(ok, t, 0).astype("f4") for t in (u, w))
        d = cv2.remap(np.log(np.maximum(q[..., 0], 1e-3)), u, w, cv2.INTER_LINEAR) - np.log(np.maximum(z, 1e-3))
        n = cv2.remap(q[..., 1:], u, w, cv2.INTER_LINEAR)
        if base is None:
            base = nearest_fill(np.where(ok, d, np.nan).astype("f4"))
            fill = [nearest_fill(np.where(ok, n[..., i], np.nan).astype("f4")) for i in range(3)]
            total, weight, normal = 1e-3 * base, np.full_like(base, 1e-3), 1e-3 * np.stack(fill, -1)
            continue
        # Chaque vue a sa propre échelle : l'écart avec la vue large, très lissé, la corrige.
        gap = cv2.resize(np.where(ok, d - base, 0).astype("f4"), None, fx=.25, fy=.25, interpolation=cv2.INTER_AREA)
        known = cv2.resize(ok.astype("f4"), None, fx=.25, fy=.25, interpolation=cv2.INTER_AREA) > .99
        gap = median_filter(np.where(known, gap, np.median(gap[known])), 41)
        gap = gaussian_filter(np.where(known, gap, 0), 8) / np.maximum(gaussian_filter(known.astype("f4"), 8), 1e-4)
        gap = cv2.resize(gap.astype("f4"), (d.shape[1], d.shape[0]), interpolation=cv2.INTER_CUBIC)
        edge = np.minimum(np.minimum(u, W - u) / W, np.minimum(w, H - w) / H)
        s = np.where(ok, np.clip(edge / .1, 0, 1), 0)
        s = s * s * (3 - 2 * s)
        total, weight, normal = total + np.where(ok, (d - gap) * s, 0), weight + s, normal + n * s[..., None]
    return total / weight, normal / np.linalg.norm(normal, axis=-1, keepdims=True)


def floor_plane(pts):
    """Plan du sol par tirages aléatoires, puis moindres carrés : (normale vers le haut, hauteur de l'œil)."""
    rng = np.random.default_rng(0)
    some = pts[::97]
    best = 0, None
    for _ in range(400):
        a = pts[rng.integers(0, len(pts), 3)]
        n = np.cross(a[1] - a[0], a[2] - a[0])
        n = n / (np.linalg.norm(n) + 1e-12) * np.sign(n[1])
        if n[1] > .94:
            score = (np.abs(some @ n - n @ a[0]) < .01 * np.linalg.norm(some, axis=1) + .02).sum()
            if score > best[0]:
                best = score, (n, -(n @ a[0]))
    n, k = best[1]
    a = pts[np.abs(pts @ n + k) < .06 * k]
    c = a.mean(0)
    n = np.linalg.svd((a - c)[::53], full_matrices=False)[2][2]
    n *= np.sign(n[1])
    return n, -(n @ c)


def level(logr, v, lon, lat, eye, flat_zone):
    """Met à l'échelle et cale le sol sur un plan horizontal, à la hauteur de l'œil. Les objets suivent le sol qui les porte."""
    r = np.exp(logr)
    n, k = floor_plane((r[..., None] * v)[(lat < -4) & (r < 40)])
    r = r * eye / k
    high = (r[..., None] * v) @ n + eye
    ground = (np.abs(high) < .05 * eye + .012 * r) & (lat < -2)
    flat = eye / np.maximum(-v[..., 1], 1e-4)
    # Correction moyenne du sol, par cap et par distance estimée, étendue de proche en proche puis lissée.
    bins = np.log(np.geomspace(1.2, 90, 45))
    i = np.clip(np.digitize(np.log(r), bins), 0, 45)
    j = np.clip(((lon - lon.min()) / 2).astype(int), 0, 200)
    shape = 46, j.max() + 1
    cell = i * shape[1] + j
    count = np.bincount(cell[ground], minlength=shape[0] * shape[1]).reshape(shape).astype("f4")
    gain = np.bincount(cell[ground], np.log(flat / r)[ground], minlength=shape[0] * shape[1]).reshape(shape)
    table = nearest_fill(np.where(count > 25, gain / np.maximum(count, 1), np.nan).astype("f4"))
    table = gaussian_filter(np.clip(table, -.3, .9), (1.6, 1.6), mode="nearest")
    fi, fj = (np.log(r) - bins[0]) / (bins[1] - bins[0]) + .5, (lon - lon.min()) / 2 - .5
    r = r * np.exp(cv2.remap(table.astype("f4"), fj.astype("f4"), fi.astype("f4"), cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE))
    y = r * v[..., 1] + eye
    near = np.clip((.16 + .006 * r - np.abs(y)) / .08, 0, 1) * (lat < -1.5)      # tout ce qui touche presque le sol y est posé
    near = np.where((lat < -17) & (y < .5) | flat_zone, 1, near)
    print("  sol : hauteur estimée %.2f m, pente %.1f° ; %d %% du décor" % (k, np.degrees(np.arccos(n[1])), 100 * (near > .5).mean()))
    return np.where(near > 0, np.exp(np.log(r) * (1 - near) + np.log(flat) * near), r), near


# --- lumière ----------------------------------------------------------------------------------------------------

def darken(im, p, lon, lat):
    """Passe la photo en nuit : la lumière du jour s'éteint, seuls restent les tubes du fond."""
    if "night" in p:
        a = np.array(p["night"], float)
        num = den = 0
        for x, y, g in a:
            w = 1 / ((lon - x) ** 2 + 2.2 * (lat - y) ** 2 + 30) ** 1.8
            num, den = num + w * np.log(g), den + w
        im = im * np.exp(num / den)[..., None].astype("f4")
        Y = im.mean(-1)
        for b in p.get("dark", []):
            x, y = np.array(b, float).T
            inside = np.clip(np.minimum(np.minimum(lon - x.min(), x.max() - lon), np.minimum(lat - y.min(), y.max() - lat)) / .3, 0, 1)
            lit = np.clip((Y / .035) - 1, 0, 1)                      # seulement les vitres claires
            im = im * (1 - .93 * inside * lit)[..., None]
    return im


def smooth_light(Y, r, n, v, k):
    """Éclairement lissé (log), sans traverser les arêtes : seuls comptent les voisins posés sur la même surface."""
    P = r[..., None] * v
    num = den = 0
    logy = np.log(np.maximum(Y, 1e-5))
    reach = np.arange(-round(4.5 * k), round(4.5 * k) + 1, max(1, round(.45 * k)))
    pad = reach.max()
    grow = lambda a: np.pad(a, [(pad, pad), (pad, pad)] + [(0, 0)] * (a.ndim - 2), mode="edge")
    gy, gp, gn = grow(logy), grow(P), grow(n)
    h, w = Y.shape
    for dy in reach:
        for dx in reach:
            s = np.s_[pad + dy:pad + dy + h, pad + dx:pad + dx + w]
            off = np.abs(((gp[s] - P) * n).sum(-1)) / (.02 * r + .04)
            wgt = np.exp(-(dx * dx + dy * dy) / (2 * (1.7 * k) ** 2) - off ** 2) * np.maximum((gn[s] * n).sum(-1), 0) ** 6 + 1e-9
            num, den = num + wgt * gy[s], den + wgt
    return num / den


def main(work, names):
    work = Path(work)
    for name in names or PLACES:
        p = PLACES[name]
        print(name, flush=True)
        if not (work / f"{name}_net.npy").exists():
            path = fetch(HDRI.format(p["hdri"]), work / (p["hdri"] + ".hdr"))
            im, sky = crop(path, p)
            np.save(work / f"{name}_ciel.npy", sky)
            im = erase(im, p, session(fetch(MODELS["lama.onnx"], work / "lama.onnx"))) if p["erase"] else im
            if "glass" in p:
                im = frost(im, p, crop(path, dict(p, heading=p["heading"] + 180))[0][:, ::-1])
            np.save(work / f"{name}_net.npy", im)
        im = np.load(work / f"{name}_net.npy").astype(np.float32)
        views = cached(work / f"{name}_vues.npy", lambda: measure(im, p, session(fetch(MODELS["m3d.onnx"], work / "m3d.onnx"))))
        dst = OUT / name
        dst.mkdir(parents=True, exist_ok=True)

        lon, lat, v = directions(RELIEF, p["turn"])
        logr, n = assemble(views, v)
        def inside(poly):
            m = np.zeros(lon.shape, np.uint8)
            return cv2.fillPoly(m, [np.round([[(a - lon.min()) * RELIEF, (LAT[1] - b) * RELIEF] for a, b in poly]).astype(np.int32)], 1)

        if "sky" in p:
            m, photo = inside(p["sky"]), lookup(im, lon, lat)
            m &= (photo[..., 0] > .55 * photo[..., 2]).astype(np.uint8)          # bleu nuit, pas les façades
            logr[cv2.morphologyEx(m, cv2.MORPH_OPEN, np.ones((5, 5))) > 0] = np.log(120)
        r, ground = level(logr, v, lon - p["turn"], lat, p["eye"], inside(p["floor"]) > 0 if "floor" in p else False)
        n = np.where(ground[..., None] > .5, (0, 1, 0), n)
        if "door" in p:
            m, (hall, side, _) = inside(p["door"]) > 0, corridor(lon, lat, p)
            r, n = np.where(m, hall, r), np.where(m[..., None], side, n)
        spin = view_axes(p["turn"], 0)               # du repère de travail vers celui du jeu, centré sur la vue
        v, n = v @ spin, n @ spin
        lon3, lat3, _ = directions(PHOTO, p["turn"])
        big = darken(lookup(im, lon3, lat3, cv2.INTER_CUBIC), p, lon3, lat3)
        added, hides = things(work, p), np.zeros(r.shape, "f4")
        if added:
            shade = objets.shadow(added, r[..., None] * v + (0, p["eye"], 0), n, p["lamps"], p["ambient"])
            big *= cv2.resize(shade, big.shape[1::-1])[..., None]
            for o in added:
                for k in (PHOTO, RELIEF):
                    win, cover, color, far, side = objets.render(o, p["eye"], (k, LON[0], LAT[1], *lon3.shape[::-1]) if k == PHOTO else
                                                                 (k, LON[0], LAT[1], *r.shape[::-1]), p["lamps"], p["ambient"])
                    if k == PHOTO:
                        big[win] = big[win] * (1 - cover) + color[..., ::-1] * cover
                    else:
                        m = cover[..., 0] > .5
                        r[win][m], n[win][m], hides[win] = far[m], side[m], np.maximum(hides[win], cover[..., 0])

        # Éclairement lissé en basse définition, puis photo divisée par lui.
        k = LIGHT
        lon2, lat2, _ = directions(k, p["turn"])
        fine = cv2.GaussianBlur(big if added else im, (0, 0), .45 * im.shape[1] / (2 * HALF) / k)
        small = cv2.resize(fine, lon2.shape[::-1]) if added else darken(lookup(fine, lon2, lat2), p, lon2, lat2)
        size = (small.shape[1], small.shape[0])
        shrink = lambda a: cv2.resize(a.astype("f4"), size, interpolation=cv2.INTER_AREA)
        tint = np.array(p["tint"], "f4")[::-1]
        Y = (small / tint).mean(-1)
        logl = smooth_light(np.minimum(Y, 40 * np.median(Y)), shrink(r), shrink(n), shrink(v), k)
        wide = gaussian_filter(logl, 14 * k, mode="nearest")
        matter = .30 * np.clip(np.exp(.55 * (logl - wide)), .45, 2.2)
        light = np.exp(logl).astype("f4")
        glow = np.zeros((size[1] * 8, size[0] * 8), np.float32)         # part de l'éclairage du club, frontières des vitres comprises
        for pane in [q for q in p.get("glass", []) if in_club(q, p)] + ([p["door"]] if "door" in p else []):
            q = np.round([[(a - lon2.min()) * k * 8, (LAT[1] - b) * k * 8] for a, b in pane]).astype(np.int32)
            glow = cv2.fillPoly(glow, [q], 1)
        glow = cv2.resize(cv2.dilate(glow, np.ones((9, 9))), size, interpolation=cv2.INTER_AREA) * (1 - shrink(hides))

        up = cv2.resize(light, (big.shape[1], big.shape[0]), interpolation=cv2.INTER_LINEAR)
        ratio = np.maximum(big, 0) / tint / up[..., None] / AMAX
        ratio = np.clip(ratio + p.get("mute", 0) * (ratio.mean(-1, keepdims=True) - ratio), 0, 1)
        cv2.imwrite(str(dst / "photo.jpg"), np.round(255 * np.where(ratio < .0031308, 12.92 * ratio, 1.055 * ratio ** (1 / 2.4) - .055)).astype("u1"),
                    [cv2.IMWRITE_JPEG_QUALITY, 90])
        save_exr(dst / "lumiere.exr", np.dstack([glow, matter, light]))
        save_exr(dst / "relief.exr", np.dstack([np.zeros_like(r), np.zeros_like(r), r]))
        cv2.imwrite(str(dst / "normales.png"), np.round(127.5 + 127.5 * cv2.resize(n.astype("f4"), None, fx=.5, fy=.5, interpolation=cv2.INTER_AREA)[..., ::-1]).astype("u1"))
        shown = tint ** p.get("keep", 1)
        (dst / "lieu.json").write_text(json.dumps({"eye": p["eye"], "tint": [round(float(x), 3) for x in shown[::-1]]}) + "\n")
        sky = np.load(work / f"{name}_ciel.npy") * shown / tint
        a = (np.arange(512) + .5) * 360 / 512
        lo, la = np.meshgrid(np.where(a > 180, a - 360, a), 90 - (np.arange(256) + .5) * 180 / 256)
        for zone in p.get("glass", []) + [q[0] for q in p.get("paint", [])]:      # vitrines et enseignes d'origine, éteintes
            x, y = np.array(zone).T
            sky[(lo + p["turn"] > x.min()) & (lo + p["turn"] < x.max()) & (la > y.min()) & (la < y.max())] *= .1
        save_exr(dst / "ciel.exr", np.minimum(darken(sky, p, lo + p["turn"], la), 400))
        print("  ", {f.name: f"{f.stat().st_size / 1e6:.1f} Mo" for f in sorted(dst.iterdir()) if f.suffix != ".import"}, flush=True)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2:])
