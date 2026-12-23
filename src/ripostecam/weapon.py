"""Géométrie de l'arme : support de marqueurs et points clés du pistolet.

Dimensions du pistolet approchées (longueur 217 mm). À remplacer par un relevé au pied à coulisse.
"""
import cv2
import numpy as np

DICT = cv2.aruco.getPredefinedDictionary(cv2.aruco.DICT_4X4_50)

# Points clés suivis par le réseau, repère arme (mètres).
KEYPOINTS = {
    "bouche_haut": (0.0, -0.011, 0.0),
    "bouche_bas": (0.0, 0.010, 0.0),
    "guidon": (0.0, -0.022, -0.012),
    "hausse": (0.0, -0.022, -0.172),
    "culasse_ar_g": (-0.013, -0.012, -0.185),
    "culasse_ar_d": (0.013, -0.012, -0.185),
    "carcasse_av": (0.0, 0.030, -0.030),
    "pontet_av": (0.0, 0.052, -0.080),
    "crosse_av": (0.0, 0.112, -0.150),
    "crosse_ar": (0.0, 0.108, -0.197),
}
KEYPOINT_NAMES = list(KEYPOINTS)
# Points encore visibles de face quand les deux mains tiennent l'arme.
FRONT_VISIBLE = [0, 1, 2, 3, 6, 7]
KEYPOINT_XYZ = np.array([KEYPOINTS[k] for k in KEYPOINT_NAMES])


def tag_corners(center, normal, size):
    """Coins haut-gauche, haut-droit, bas-droit, bas-gauche vus depuis la caméra."""
    n = np.asarray(normal, float) / np.linalg.norm(normal)
    right = np.cross(n, [0, 1.0, 0])
    right /= np.linalg.norm(right)
    down = np.cross(-n, right)
    h = size / 2
    return np.asarray(center, float) + np.array(
        [-right * h - down * h, right * h - down * h, right * h + down * h, -right * h + down * h])


def chevron(size=0.060, angle_deg=45.0, margin=0.006, center=(0.0, 0.080, -0.030)):
    """Deux marqueurs en V, arête vers l'écran, sous le rail. Renvoie {id: coins 4x3}.

    La planche descend 13 mm sous le rail : plus haut, une caméra placée au-dessus de l'écran
    voit l'avant de l'arme mordre sur la bordure blanche et ne détecte plus rien.
    Le relief est indispensable : l'orientation d'un marqueur plat vu de face est mal déterminée.
    """
    a = np.radians(angle_deg)
    half = size / 2 + margin
    tags = {}
    for i, side in enumerate((-1, 1)):
        c = np.array(center) + [side * half * np.cos(a), 0, -half * np.sin(a)]
        tags[i] = tag_corners(c, [side * np.sin(a), 0, np.cos(a)], size)
    return tags


def flat(size=0.060, center=(0.0, 0.080, -0.030)):
    return {0: tag_corners(center, [0, 0, 1.0], size)}


def marker_sheet(size=0.060, margin=0.006, dpi=600):
    """Planche à imprimer à 100 % puis à plier sur la ligne centrale : id 1 à gauche, id 0 à droite."""
    px = lambda m: int(round(m / 0.0254 * dpi))
    s, b = px(size), px(margin)
    img = np.full((s + 2 * b, 2 * (s + 2 * b)), 255, np.uint8)
    for col, tag in enumerate((1, 0)):
        x = col * (s + 2 * b) + b
        img[b:b + s, x:x + s] = cv2.aruco.generateImageMarker(DICT, tag, s)
    fold = s + 2 * b
    img[:b // 2, fold - 1:fold + 1] = 0
    img[-(b // 2):, fold - 1:fold + 1] = 0
    return img
