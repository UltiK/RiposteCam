"""Suivi de l'arme par marqueurs ArUco en V."""
import cv2
import numpy as np

from .geometry import Pose
from .weapon import DICT, chevron

MAX_REPROJ_PX = 3.0
APRILTAG_OFFSET = 0.5  # cette méthode place l'origine au coin du pixel et non à son centre


class MarkerTracker:
    def __init__(self, camera, tags=None):
        self.camera = camera
        self.tags = tags or chevron()
        p = cv2.aruco.DetectorParameters()
        # Nettement plus précis que SUBPIX sur de petits marqueurs (coins à 0,1 px contre 0,3 à 0,6).
        p.cornerRefinementMethod = cv2.aruco.CORNER_REFINE_APRILTAG
        p.minMarkerPerimeterRate = 0.01
        self._precise = cv2.aruco.ArucoDetector(DICT, p)
        # L'affinage AprilTag coûte ~1 s sur une image entière : on localise d'abord sans affiner.
        q = cv2.aruco.DetectorParameters()
        q.minMarkerPerimeterRate = 0.01
        self._fast = cv2.aruco.ArucoDetector(DICT, q)
        self._roi = None
        self._last = None

    def _detect(self, detector, gray, roi, offset=0.0):
        x0, y0, x1, y1 = roi
        corners, ids, _ = detector.detectMarkers(gray[y0:y1, x0:x1])
        if ids is None:
            return {}
        return {int(i): c.reshape(4, 2) + [x0, y0] - offset for i, c in zip(ids.ravel(), corners) if int(i) in self.tags}

    def track(self, gray):
        """Pose de l'arme dans le repère caméra, ou None."""
        h, w = gray.shape[:2]
        found = self._refine(gray, self._roi) if self._roi else {}
        if len(found) < len(self.tags):
            coarse = self._detect(self._fast, gray, (0, 0, w, h))
            if len(coarse) > len(found):
                found = self._refine(gray, self._around(coarse, w, h)) or found
        if not found:
            self._roi = self._last = None
            return None
        self._roi = self._around(found, w, h)
        img = np.concatenate([found[i] for i in found])
        pose = self._solve(np.concatenate([self.tags[i] for i in found]), img)
        self._last = pose
        return pose

    def _refine(self, gray, roi):
        return self._detect(self._precise, gray, roi, APRILTAG_OFFSET)

    @staticmethod
    def _around(found, w, h):
        img = np.concatenate(list(found.values()))
        lo, hi = img.min(0), img.max(0)
        pad = max(30.0, 0.5 * (hi - lo).max())
        return (int(max(0, lo[0] - pad)), int(max(0, lo[1] - pad)),
                int(min(w, hi[0] + pad)), int(min(h, hi[1] + pad)))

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
