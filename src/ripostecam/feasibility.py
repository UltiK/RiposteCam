"""Phase 0 : précision de visée attendue selon caméra, distance et type de suivi.

Propagation au premier ordre du bruit de détection (pixels) vers le point visé (cm).
Ne modélise ni flou de bougé, ni erreur de calibration : ce sont des bornes optimistes.
"""
import numpy as np

from . import weapon
from .geometry import Camera, Pose, aim_pose, camera_in_screen, hit_screen

CAMERAS = {
    "webcam 1080p": (Camera.from_fov(1920, 1080, 70), 1.0),
    "webcam 4K": (Camera.from_fov(3840, 2160, 70), 1.0),
    "industrielle 1440px, optique 40°": (Camera.from_fov(1440, 1080, 40), 1.0),
}
CENTER_CAM = [camera_in_screen((0, -0.45, 0), 5)]
STEREO = [camera_in_screen((-0.7, -0.45, 0), 5), camera_in_screen((0.7, -0.45, 0), 5)]


def _tags(d):
    return np.concatenate(list(d.values()))


# nom : (points 3D, caméras, bruit pixel)
SETUPS = {
    "sans marqueur, mains masquantes, 1 caméra": (weapon.KEYPOINT_XYZ[weapon.FRONT_VISIBLE], CENTER_CAM, 1.5),
    "sans marqueur, 1 caméra": (weapon.KEYPOINT_XYZ, CENTER_CAM, 1.5),
    "sans marqueur, 2 caméras": (weapon.KEYPOINT_XYZ, STEREO, 1.5),
    "marqueur plat, 1 caméra": (_tags(weapon.flat()), CENTER_CAM, 0.25),
    "marqueurs en V, 1 caméra": (_tags(weapon.chevron()), CENTER_CAM, 0.25),
    "marqueurs en V, 2 caméras": (_tags(weapon.chevron()), STEREO, 0.25),
}


def _aimed_yaw_facing(cams, distance):
    # Les caméras latérales sont orientées vers le tireur.
    out = []
    for c in cams:
        yaw = np.degrees(np.arctan2(c.t[0], distance))
        out.append(camera_in_screen(c.t, 5, yaw))
    return out


def aim_sigma(points, cams, cam, noise_px, distance, target=(0.3, 0.1)):
    """Écart-type (m) du point visé, moyenne quadratique des axes x et y."""
    base = aim_pose((0.05, -0.05, -distance), target)
    cams = _aimed_yaw_facing(cams, distance)

    def moved(d):
        return Pose(Pose.from_rvec(d[:3], np.zeros(3)).R @ base.R, base.t + d[3:])

    def pixels(d):
        p = moved(d).apply(points)
        return np.concatenate([cam.project(c.inv().apply(p)).ravel() for c in cams])

    def jac(f, eps=1e-5):
        return np.stack([(f(e) - f(-e)) / (2 * eps) for e in np.eye(6) * eps], axis=1)

    J = jac(pixels)
    A = jac(lambda d: hit_screen(moved(d)))
    cov = A @ np.linalg.pinv(J.T @ J) @ A.T * noise_px ** 2
    return float(np.sqrt(np.trace(cov) / 2))


def table(distances=(1.0, 1.5, 2.0, 3.0, 4.0)):
    rows = []
    for cam_name, (cam, scale) in CAMERAS.items():
        for name, (pts, cams, noise) in SETUPS.items():
            rows.append((cam_name, name, [100 * aim_sigma(pts, cams, cam, noise * scale, d) for d in distances]))
    return distances, rows


def tag_pixels(cam, size, distance):
    return cam.K[0, 0] * size / distance


def report():
    distances, rows = table()
    lines = ["| Caméra | Suivi | " + " | ".join(f"{d:g} m" for d in distances) + " |",
             "|---|---|" + "---|" * len(distances)]
    lines += [f"| {c} | {n} | " + " | ".join(f"{v:.1f}" for v in vals) + " |" for c, n, vals in rows]
    return "Écart-type du point visé, en cm, par image et sans filtrage\n\n" + "\n".join(lines)
