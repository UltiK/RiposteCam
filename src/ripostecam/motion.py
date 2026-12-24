"""Netteté des marqueurs en mouvement, pour l'écran de débogage : flou, temps de pose de la caméra, images où l'arme a été perdue."""
from collections import deque

import cv2
import numpy as np

WINDOW = 10.0       # s, durée du bilan
GAP = 0.7           # s : une absence plus longue n'est pas une perte, l'arme a été baissée
EDGE = 0.04         # part de l'image : au bord, l'arme est sortie du cadre
FAST = 250.0        # pixels par seconde : en deçà, le flou ne dit rien du temps de pose
STEADY = 40.0       # et en deçà, le flou est celui de l'objectif
SHARP = 2.0         # pixels, flou de l'objectif tant qu'on ne l'a pas mesuré
ENOUGH = 8          # mesures avant d'annoncer un temps de pose
SHORT = 1.12        # la pente la plus forte raccourcit un peu le flou ; réglé en simulation, de 1/60 à 1/500 s


def smears(gray, quad):
    """Largeur du passage du noir au blanc sur chaque bord du marqueur, en pixels, et direction vers l'extérieur."""
    q, widths, normals = np.asarray(quad, float), [], []
    for i in range(4):
        a, b = q[i], q[(i + 1) % 4]
        side = np.linalg.norm(b - a)
        if side < 12:
            return None
        n = np.array([b[1] - a[1], a[0] - b[0]]) / side
        u = np.linspace(0.15, 0.85, 40)[:, None, None] * (b - a)
        v = np.arange(-0.16 * side, 0.12 * side, 0.5)      # du bord noir à la bordure blanche, sans en sortir
        pts = (a + u + v[None, :, None] * n).astype(np.float32)
        p = cv2.remap(gray, pts[..., 0], pts[..., 1], cv2.INTER_LINEAR).astype(float).mean(0)
        slope = (p[2:] - p[:-2]).max()                     # sur un pixel
        if slope < 1:
            return None
        widths.append(np.ptp(p) / slope)
        normals.append(n)
    return np.array(widths), np.array(normals)


class Motion:
    def __init__(self):
        self.clear()

    def clear(self):
        self._last = deque(maxlen=3)        # [instant, coins, flous] des dernières images où l'arme est vue
        self._blurs, self._still, self._poses, self._frames = deque(), deque(), deque(), deque()
        self._missing, self._near, self._at = [], False, None

    def image(self, t, gray, found, seen):
        """found : coins lus, {identifiant: 4 points} ; seen : l'arme est localisée."""
        if self._at is not None and t - self._at > 1:      # l'écran de débogage était fermé
            self.clear()
        self._at = t
        h, w = gray.shape[:2]
        for d in (self._blurs, self._still, self._poses, self._frames):
            while d and t - d[0][0] > WINDOW:
                d.popleft()
        if not seen:
            self._missing.append(t)
            self._last.clear()
            return
        pts = np.concatenate(list(found.values()))
        near = bool((pts.min(0) < EDGE * np.array([w, h])).any() or (pts.max(0) > (1 - EDGE) * np.array([w, h])).any())
        if self._missing and self._frames and t - self._frames[-1][0] < GAP and not (near or self._near):
            self._frames.extend((m, False) for m in self._missing)
        self._missing, self._near = [], near
        self._frames.append((t, True))
        blur = {i: s for i, q in found.items() if (s := smears(gray, q)) is not None}
        if blur:
            self._blurs.append((t, max(s[0].max() for s in blur.values())))
        self._last.append((t, found, blur))
        if len(self._last) == 3:
            self._expose(*self._last)

    def _expose(self, before, now, after):
        """Un bord qui avance s'étale d'autant plus que la pose est longue."""
        dt = after[0] - before[0]
        if not 0 < dt < 0.12:
            return
        for i in before[1].keys() & now[2].keys() & after[1].keys():
            middle = lambda q: (np.asarray(q) + np.roll(q, -1, 0)) / 2
            v = (middle(after[1][i]) - middle(before[1][i])) / dt
            widths, normals = now[2][i]
            across = abs((v * normals).sum(1))
            for speed, width in zip(across, widths):
                if np.linalg.norm(v, axis=1).max() < STEADY:
                    self._still.append((now[0], width))
                elif speed > FAST:
                    self._poses.append((now[0], speed, width))

    def report(self):
        """Bilan des dix dernières secondes. blur : pixels ; exposure : s ; lost : part des images ; hole : s."""
        out = {}
        if self._blurs:
            out["blur"] = round(float(np.percentile([b for _, b in self._blurs], 95)), 1)
        if len(self._poses) >= ENOUGH:
            still = np.median([w for _, w in self._still]) if len(self._still) >= ENOUGH else SHARP
            _, speed, width = np.array(self._poses).T
            out["exposure"] = round(SHORT * float(np.median(np.sqrt(np.maximum(width ** 2 - still ** 2, 0)) / speed)), 5)
        if len(self._frames) > 1:
            t, ok = np.array(self._frames, float).T
            seen = t[ok > 0]
            out["lost"] = round(float(1 - ok.mean()), 3)
            hole = max((b - a for a, b in zip(seen, seen[1:]) if ((t > a) & (t < b)).any()), default=0.0)
            out["hole"] = round(float(hole), 3)
        return out
