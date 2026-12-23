"""Image de synthèse des marqueurs vus par la caméra."""
import cv2
import numpy as np

from ripostecam.weapon import DICT

SS = 4  # suréchantillonnage


def render(camera, weapon_in_cam, tags, rng, noise=3.0, blur=0.6):
    w, h = camera.size
    pts = {i: camera.project(weapon_in_cam.apply(c)) for i, c in tags.items()}
    allp = np.concatenate(list(pts.values()))
    pad = np.ptp(allp, 0).max() * 0.4 + 10
    lo = np.floor(allp.min(0) - pad).astype(int)
    n = np.ceil(allp.max(0) + pad).astype(int) - lo
    patch = np.full((n[1] * SS, n[0] * SS), 90, np.uint8)
    s, m = 480, 48
    tex = np.full((s + 2 * m, s + 2 * m), 235, np.uint8)
    for i, p in pts.items():
        tex[m:m + s, m:m + s] = np.where(cv2.aruco.generateImageMarker(DICT, i, s) > 0, 235, 25)
        src = np.float32([[m, m], [m + s, m], [m + s, m + s], [m, m + s]]) - 0.5
        H = cv2.getPerspectiveTransform(src, np.float32((p - lo + 0.5) * SS - 0.5))
        size = patch.shape[::-1]
        mask = cv2.warpPerspective(np.full_like(tex, 255), H, size)
        patch = np.where(mask > 127, cv2.warpPerspective(tex, H, size, flags=cv2.INTER_AREA), patch)
    small = cv2.resize(patch, tuple(int(v) for v in n), interpolation=cv2.INTER_AREA)
    img = np.full((h, w), 90, float)
    x0, y0, x1, y1 = max(lo[0], 0), max(lo[1], 0), min(lo[0] + n[0], w), min(lo[1] + n[1], h)
    img[y0:y1, x0:x1] = small[y0 - lo[1]:y1 - lo[1], x0 - lo[0]:x1 - lo[0]]
    img = cv2.GaussianBlur(img, (0, 0), blur) + rng.normal(0, noise, img.shape)
    return np.clip(img, 0, 255).astype(np.uint8)
