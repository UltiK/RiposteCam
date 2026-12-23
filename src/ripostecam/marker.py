"""Suivi de l'arme par marqueurs ArUco en V."""
import cv2
import numpy as np

from .geometry import Pose
from .weapon import DICT, chevron

MAX_REPROJ_PX = 3.0


class MarkerTracker:
    def __init__(self, camera, tags=None):
        self.camera = camera
        self.tags = tags or chevron()
        p = cv2.aruco.DetectorParameters()
        p.cornerRefinementMethod = cv2.aruco.CORNER_REFINE_SUBPIX
        p.cornerRefinementWinSize = 4
        p.minMarkerPerimeterRate = 0.01
        self._det = cv2.aruco.ArucoDetector(DICT, p)
        self._roi = None
        self._last = None

    def _detect(self, gray, roi):
        x0, y0, x1, y1 = roi
        corners, ids, _ = self._det.detectMarkers(gray[y0:y1, x0:x1])
        if ids is None:
            return {}
        return {int(i): c.reshape(4, 2) + [x0, y0] for i, c in zip(ids.ravel(), corners) if int(i) in self.tags}

    def track(self, gray):
        """Pose de l'arme dans le repère caméra, ou None."""
        h, w = gray.shape[:2]
        found = self._detect(gray, self._roi) if self._roi else {}
        if len(found) < len(self.tags):
            found = self._detect(gray, (0, 0, w, h)) or found
        if not found:
            self._roi = self._last = None
            return None
        img = np.concatenate([found[i] for i in found])
        lo, hi = img.min(0), img.max(0)
        pad = max(40.0, 1.0 * (hi - lo).max())
        self._roi = (int(max(0, lo[0] - pad)), int(max(0, lo[1] - pad)),
                     int(min(w, hi[0] + pad)), int(min(h, hi[1] + pad)))
        pose = self._solve(np.concatenate([self.tags[i] for i in found]), img)
        self._last = pose
        return pose

    def _solve(self, obj, img):
        K, D = self.camera.K, self.camera.dist
        starts = []
        if self._last is not None:
            starts.append((self._last.rvec, self._last.t))
        if len(obj) == 4:
            # Un seul marqueur : deux solutions possibles, départagées par la pose précédente.
            _, rv, tv, _ = cv2.solvePnPGeneric(obj, img, K, D, flags=cv2.SOLVEPNP_IPPE)
            if not starts:
                return None  # ambigu : on attend de voir les deux marqueurs
        else:
            _, rv, tv, _ = cv2.solvePnPGeneric(obj, img, K, D, flags=cv2.SOLVEPNP_SQPNP)
        starts += [(r.ravel(), t.ravel()) for r, t in zip(rv, tv)]
        best = None
        for r, t in starts:
            r, t = cv2.solvePnPRefineLM(obj, img, K, D, np.array(r, float).reshape(3, 1),
                                        np.array(t, float).reshape(3, 1))
            err = np.sqrt(np.mean(np.sum((cv2.projectPoints(obj, r, t, K, D)[0].reshape(-1, 2) - img) ** 2, 1)))
            jump = 0.0
            if len(obj) == 4:
                jump = np.linalg.norm(Pose.from_rvec(r, t).R - self._last.R)
            if t[2, 0] > 0 and err < MAX_REPROJ_PX and (best is None or err + jump < best[0]):
                best = (err + jump, Pose.from_rvec(r, t))
        return best[1] if best else None
