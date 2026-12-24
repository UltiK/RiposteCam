"""Suivi sans marqueur : un réseau entraîné sur un modèle 3D texturé avec les photos de l'arme."""
from pathlib import Path

import cv2
import numpy as np

from .geometry import Pose
from .weapon import KEYPOINT_XYZ

MODEL = Path(__file__).parent / "models" / "m9.onnx"
SIZE = 192
CROP_M = 0.32                                # largeur de scène couverte par la vignette
CENTER = np.array([0.0, 0.045, -0.075])      # point de l'arme placé au centre de la vignette
MIN_PRESENT = 0.8
CONFIRM = 3                                  # images cohérentes exigées avant d'annoncer une arme
MAX_RMS = 0.045                              # erreur de reprojection admise, en fraction de vignette


def session(path=MODEL):
    import onnxruntime as ort
    ort.set_default_logger_severity(3)
    wanted = ["CUDAExecutionProvider", "CoreMLExecutionProvider", "CPUExecutionProvider"]
    opt = ort.SessionOptions()
    opt.intra_op_num_threads = 4
    return ort.InferenceSession(str(path), opt, providers=[p for p in wanted if p in ort.get_available_providers()])


class PhotoTracker:
    def __init__(self, camera, model=MODEL):
        self.camera = camera
        self.net = session(model)
        self._crop = self._last = None
        self._grid = 0
        self._hits = 0

    def use(self, camera):
        """Change de caméra sans recharger le réseau."""
        self.camera = camera
        self._crop = self._last = None
        self._grid = self._hits = 0

    def track(self, bgr, hint=None):
        """Pose de l'arme (repère caméra) ou None. hint : pixel proche des poignets, s'il est connu."""
        before = self._last
        pose = self._find(bgr, hint)
        steady = pose is not None and before is not None and np.linalg.norm(pose.t - before.t) < 0.15 \
            and np.trace(pose.R @ before.R.T) > 1 + 2 * np.cos(np.radians(20))
        self._hits = 0 if pose is None else self._hits + 1 if steady else max(1, self._hits - 1)
        return pose if self._hits >= CONFIRM else None

    def _find(self, bgr, hint):
        if self._crop is not None:
            pose = self._try(bgr, self._crop)
            if pose is not None:
                return pose
            self._crop = self._last = None
        # Recherche : autour des mains, sinon balayage de l'image réparti sur plusieurs images.
        f = self.camera.K[0, 0]
        tries = self._sweep(f) if hint is None else [(hint[0], hint[1], CROP_M * f / z) for z in (1.2, 2.0)]
        best = max(tries, key=lambda c: self._infer(bgr, c)[2])
        # Deux passes : la première recentre la vignette, la seconde affine.
        return None if self._try(bgr, best) is None else self._try(bgr, self._crop)

    def _sweep(self, f):
        w, h = self.camera.size
        cells = [(x, y, s) for s in (CROP_M * f / 1.8, CROP_M * f / 1.1)
                 for y in np.arange(s / 2, h, s * 0.45) for x in np.arange(s / 2, w, s * 0.45)]
        cells.sort(key=lambda c: abs(c[0] - w / 2) + abs(c[1] - h / 2))
        n = 6
        out = [cells[(self._grid + i) % len(cells)] for i in range(n)]
        self._grid = (self._grid + n) % len(cells)
        return out

    def _infer(self, bgr, crop):
        cx, cy, s = crop
        k = SIZE / s
        M = np.float32([[k, 0, SIZE / 2 - 0.5 - k * cx], [0, k, SIZE / 2 - 0.5 - k * cy]])
        if k < 0.6:  # évite le repliement quand on réduit beaucoup
            q = cv2.warpAffine(bgr, M * 2 + np.float32([[0, 0, .5], [0, 0, .5]]), (2 * SIZE, 2 * SIZE), borderMode=cv2.BORDER_REPLICATE)
            v = cv2.resize(q, (SIZE, SIZE), interpolation=cv2.INTER_AREA)
        else:
            v = cv2.warpAffine(bgr, M, (SIZE, SIZE), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
        x = v[:, :, ::-1].transpose(2, 0, 1)[None].astype(np.float32) / 255
        xy, sigma, present = self.net.run(None, {"image": x})
        return (xy[0] - M[:, 2]) / k, sigma[0] / k, float(present[0])

    def _try(self, bgr, crop):
        xy, sigma, present = self._infer(bgr, crop)
        if present < MIN_PRESENT:
            return None
        pose = self._solve(xy.astype(float), sigma.astype(float), crop[2])
        if pose is None:
            return None
        c = self.camera.project(pose.apply(CENTER[None]))[0]
        self._crop = (c[0], c[1], CROP_M * self.camera.K[0, 0] / pose.t[2])
        self._last = pose
        return pose

    def _solve(self, xy, sigma, side):
        K, D = self.camera.K, self.camera.dist
        order = np.argsort(sigma)
        keep = order[:max(6, int((sigma < 0.05 * side).sum()))]
        starts = [] if self._last is None else [np.r_[self._last.rvec, self._last.t]]
        try:
            ok, rv, tv, _ = cv2.solvePnPGeneric(KEYPOINT_XYZ[keep], xy[keep], K, D, flags=cv2.SOLVEPNP_SQPNP)
        except cv2.error:  # points confondus : ce n'est pas une arme
            return None
        starts += [np.r_[r.ravel(), t.ravel()] for r, t in zip(rv, tv)] if ok else []
        best = None
        for p in starts:
            p, cost, err = self._refine(p, xy, sigma)
            if p is not None and (best is None or cost < best[0]):
                best = (cost, p, err)
        if best is None:
            return None
        _, p, err = best
        rms = np.sqrt(np.average(err ** 2, weights=1 / sigma ** 2))
        pose = Pose.from_rvec(p[:3], p[3:])
        # L'arme doit pointer globalement vers la caméra et se trouver devant elle.
        if rms > MAX_RMS * side or not 0.3 < pose.t[2] < 6 or pose.R[2, 2] > -0.3:
            return None
        return pose

    def _refine(self, p, xy, sigma, steps=8):
        """Gauss-Newton pondéré par l'incertitude du réseau, robuste aux points aberrants."""
        cost = err = None
        for _ in range(steps):
            proj, J = cv2.projectPoints(KEYPOINT_XYZ, p[:3], p[3:], self.camera.K, self.camera.dist)[:2]
            r = (proj.reshape(-1, 2) - xy)
            err = np.linalg.norm(r, axis=1)
            u = err / sigma
            w = np.repeat(np.where(u < 2, 1.0, 2 / np.maximum(u, 1e-9)) / sigma ** 2, 2)
            cost = float(np.where(u < 2, u ** 2, 4 * u - 4).sum())
            J = J[:, :6]
            try:
                d = np.linalg.solve((J.T * w) @ J + 1e-9 * np.eye(6), -(J.T * w) @ r.ravel())
            except np.linalg.LinAlgError:
                return None, None, None
            p = p + d
            if not np.isfinite(p).all() or abs(p).max() > 50:
                return None, None, None
            if abs(d).max() < 1e-6:
                break
        return p, cost, err
