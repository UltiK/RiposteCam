"""Mesure du support réel : pliage de la planche et champ de la caméra.

Quelques degrés d'écart sur le pli suffisent à rendre la pose incohérente, donc à perdre l'arme alors
que les deux marqueurs sont bien lus. Ces valeurs se déduisent d'images où l'arme bouge.
"""
import cv2
import numpy as np
from scipy.optimize import least_squares
from scipy.sparse import lil_matrix

from .geometry import Camera
from .marker import MarkerTracker
from .weapon import chevron

MIN_VIEWS = 15
MAX_VIEWS = 60


def tags_for(fold_deg, margin_mm=6.0):
    """fold_deg : angle intérieur entre les deux faces, 90 pour un pli à angle droit.

    margin_mm : distance du bord noir à l'arête. L'épaisseur du carton l'allonge au-delà des 6 mm imprimés.
    """
    return chevron(angle_deg=(180.0 - fold_deg) / 2, margin=margin_mm / 1000)


def fit(views, size):
    """views : liste de {0: coins, 1: coins}. Renvoie (pli, marge en mm, champ horizontal, erreur médiane en px)."""
    if len(views) < MIN_VIEWS:
        raise ValueError(f"marqueurs vus ensemble sur {len(views)} images, il en faut au moins {MIN_VIEWS}")
    views = [views[i] for i in np.unique(np.linspace(0, len(views) - 1, MAX_VIEWS).astype(int))]
    img = np.array([np.concatenate([v[0], v[1]]) for v in views], float)
    n = len(img)

    def model(p):
        obj = tags_for(100 * p[0], 10 * p[1])
        cam = Camera.from_fov(*size, 100 * p[2])
        return np.concatenate([obj[0], obj[1]]), cam.K

    obj, K = model([0.9, 0.6, 0.65])
    start = [0.9, 0.6, 0.65]
    for q in img:
        _, r, t = cv2.solvePnP(obj, q, K, None, flags=cv2.SOLVEPNP_SQPNP)
        start += [*r.ravel(), *t.ravel()]

    def residual(p):
        obj, K = model(p)
        return np.concatenate([(cv2.projectPoints(obj, p[3 + 6 * i:6 + 6 * i], p[6 + 6 * i:9 + 6 * i], K, None)[0]
                                .reshape(-1, 2) - img[i]).ravel() for i in range(n)])

    pattern = lil_matrix((16 * n, len(start)), dtype=int)
    pattern[:, :3] = 1
    for i in range(n):
        pattern[16 * i:16 * (i + 1), 3 + 6 * i:9 + 6 * i] = 1
    lo, hi = np.full(len(start), -np.inf), np.full(len(start), np.inf)
    lo[:3], hi[:3] = (0.5, 0.2, 0.3), (1.5, 1.5, 1.2)
    s = least_squares(residual, start, jac_sparsity=pattern, x_scale="jac", loss="soft_l1", bounds=(lo, hi), max_nfev=200)
    err = np.linalg.norm(residual(s.x).reshape(-1, 2), axis=1)
    return float(100 * s.x[0]), float(10 * s.x[1]), float(100 * s.x[2]), float(np.median(err))


def measure(images, size):
    """images : images BGR successives. Ne garde que celles où les deux marqueurs sont lus."""
    tracker, views = MarkerTracker(Camera.from_fov(*size, 65)), []
    for bgr in images:
        found = tracker._detect(cv2.cvtColor(bgr, cv2.COLOR_BGR2GRAY), (0, 0, *size))
        if len(found) == 2:
            views.append(found)
    return (*fit(views, size), len(views))
