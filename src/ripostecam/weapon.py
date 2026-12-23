"""Géométrie du KWA M9 Tactical : support de marqueurs et points clés du pistolet.

Cotes relevées sur photos de profil, mises à l'échelle sur la longueur annoncée (216 mm).
Largeurs estimées sur la photo de face. Précision de l'ordre de 1 à 2 mm.
"""
import cv2
import numpy as np

DICT = cv2.aruco.getPredefinedDictionary(cv2.aruco.DICT_4X4_50)

# Points clés suivis par le réseau (mode photo), repère arme en mètres.
KEYPOINTS = {
    "bouche": (0.0, 0.0, 0.0),
    "guidon": (0.0, -0.014, -0.0155),
    "nez_bas": (0.0, 0.0265, -0.008),
    "rail_g": (-0.0105, 0.030, -0.022),
    "rail_d": (0.0105, 0.030, -0.022),
    "pontet_av": (0.0, 0.059, -0.088),
    "hausse_g": (-0.007, -0.0145, -0.176),
    "hausse_d": (0.007, -0.0145, -0.176),
    "levier_g": (-0.019, 0.003, -0.168),
    "levier_d": (0.019, 0.003, -0.168),
}
KEYPOINT_NAMES = list(KEYPOINTS)
KEYPOINT_XYZ = np.array([KEYPOINTS[k] for k in KEYPOINT_NAMES])
# Points restants quand la main ou l'arme elle-même cache tout l'arrière.
FRONT_VISIBLE = [0, 1, 2, 3, 4, 5]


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


def tags_for(fold_deg=90.0, margin_mm=6.0):
    """Marqueurs de la planche réelle.

    fold_deg : angle intérieur entre les deux faces, 90 pour un pli à angle droit.
    margin_mm : distance du bord noir à l'arête. L'épaisseur du carton l'allonge au-delà des 6 mm imprimés.
    """
    return chevron(angle_deg=(180.0 - fold_deg) / 2, margin=margin_mm / 1000)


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
