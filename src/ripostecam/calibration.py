"""Calibration par tir : le tireur vise des cibles connues, on en déduit la pose de l'écran et l'axe du canon.

Des a priori lâches (caméra au-dessus de l'écran) stabilisent la résolution avec peu de tirs.
"""
from dataclasses import dataclass, field

import numpy as np
from scipy.optimize import least_squares

from .geometry import Pose, camera_in_screen, hit_screen

# Écarts-types a priori : rotation caméra, position caméra (m), axe du canon.
PRIOR_SIGMA = np.array([np.radians(15)] * 3 + [0.10, 0.10, 0.10] + [np.radians(2)] * 2)
MIN_SHOTS = 5


@dataclass
class Calibration:
    camera_in_screen: Pose
    bore: tuple = (0.0, 0.0)
    rms_m: float = float("nan")
    loo_m: float = float("nan")
    rejected: list = field(default_factory=list)

    def aim(self, weapon_in_camera):
        return hit_screen(self.camera_in_screen @ weapon_in_camera, self.bore)

    def to_dict(self):
        c = self.camera_in_screen
        return {"rvec": c.rvec.tolist(), "t": c.t.tolist(), "bore": list(self.bore),
                "rms_m": self.rms_m, "loo_m": self.loo_m}

    @staticmethod
    def from_dict(d):
        return Calibration(Pose.from_rvec(d["rvec"], d["t"]), tuple(d["bore"]), d["rms_m"], d["loo_m"])


def default_calibration(screen_h, pitch_deg=5.0):
    """Hypothèse avant calibration : caméra centrée, 3 cm au-dessus de l'écran."""
    return Calibration(camera_in_screen((0, -screen_h / 2 - 0.03, 0), pitch_deg))


def _fit(prior, poses, targets, aim_sigma):
    def build(p):
        base = prior.camera_in_screen
        cam = Pose(Pose.from_rvec(p[:3], np.zeros(3)).R @ base.R, base.t + p[3:6])
        return Calibration(cam, (prior.bore[0] + p[6], prior.bore[1] + p[7]))

    def misses(c):
        return np.array([np.array([2.0, 2.0]) if (h := c.aim(w)) is None else h - t
                         for w, t in zip(poses, targets)])

    def residual(p):
        return np.concatenate([misses(build(p)).ravel() / aim_sigma, p / PRIOR_SIGMA])

    c = build(least_squares(residual, np.zeros(8), x_scale=PRIOR_SIGMA, loss="soft_l1", f_scale=3.0).x)
    return c, np.linalg.norm(misses(c), axis=1)


def solve(poses, targets, prior, aim_sigma=0.01):
    """poses : arme dans le repère caméra à chaque tir. targets : points visés (m, repère écran)."""
    poses, targets = list(poses), [np.asarray(t, float) for t in targets]
    if len(poses) < MIN_SHOTS:
        raise ValueError(f"au moins {MIN_SHOTS} tirs nécessaires, {len(poses)} reçus")
    cal, err = _fit(prior, poses, targets, aim_sigma)
    keep = [i for i in range(len(poses)) if err[i] < max(3 * np.median(err), 0.03)]
    rejected = [i for i in range(len(poses)) if i not in keep]
    if rejected and len(keep) >= MIN_SHOTS:
        poses, targets = [poses[i] for i in keep], [targets[i] for i in keep]
        cal, err = _fit(prior, poses, targets, aim_sigma)
        cal.rejected = rejected
    # Validation croisée : erreur sur un tir que la calibration n'a pas vu.
    loo = []
    for i in range(len(poses)):
        c, _ = _fit(cal, poses[:i] + poses[i + 1:], targets[:i] + targets[i + 1:], aim_sigma) \
            if len(poses) > MIN_SHOTS else (cal, None)
        h = c.aim(poses[i])
        loo.append(2.0 if h is None else np.linalg.norm(h - targets[i]))
    cal.rms_m = float(np.sqrt(np.mean(err ** 2)))
    cal.loo_m = float(np.sqrt(np.mean(np.square(loo))))
    return cal
