"""Suivi de l'arme par marqueurs ArUco en V."""
import cv2
import numpy as np

from .geometry import Pose
from .weapon import DICT, chevron

MAX_REPROJ_PX = 3.0


def refine_quad(gray, quad, passes=2):
    """Coins au dixième de pixel : une droite est ajustée sur chaque bord noir/blanc, puis on les croise.

    Plus précis que cornerSubPix sur de petits marqueurs, et plus robuste que l'affinage AprilTag
    d'OpenCV, qui perd le marqueur quand sa bordure blanche ne fait que quelques pixels.
    """
    q = np.asarray(quad, float)
    for _ in range(passes):
        lines = []
        for i in range(4):
            a, b = q[i], q[(i + 1) % 4]
            side = np.linalg.norm(b - a)
            if side < 6:
                return None
            d = (b - a) / side
            n = np.array([d[1], -d[0]])                  # normale vers l'extérieur (coins en sens horaire)
            half = float(np.clip(0.09 * side, 1.5, 3.0))  # rester dans la bordure blanche
            u = np.linspace(0.12, 0.88, max(8, int(side)))[:, None, None] * (b - a)
            v = np.arange(-half, half + 1e-6, 0.25)
            pts = (a + u + v[None, :, None] * n).astype(np.float32)
            prof = cv2.remap(gray, pts[..., 0], pts[..., 1], cv2.INTER_LINEAR).astype(float)
            g = np.maximum(np.diff(prof, axis=1), 0)     # noir dedans, blanc dehors
            g[g < 0.25 * g.max(axis=1, keepdims=True)] = 0
            w = g.sum(1)
            ok = w > 0.3 * np.median(w) + 1e-6
            if ok.sum() < 5:
                return None
            off = (g[ok] @ (v[:-1] + 0.125)) / w[ok]
            t = u[ok, 0] @ d
            for _ in range(2):                           # droite robuste
                c = np.polyfit(t, off, 1)
                r = abs(off - np.polyval(c, t))
                k = r <= max(2.5 * np.median(r), 0.05)
                if k.sum() < 5:
                    break
                t, off = t[k], off[k]
            lines.append((a + n * np.polyval(c, 0), d + n * c[0]))
        new = []
        for i in range(4):
            (p, d), (r, e) = lines[i - 1], lines[i]
            M = np.stack([d, -e], 1)
            if abs(np.linalg.det(M)) < 0.1:
                return None
            new.append(p + d * np.linalg.solve(M, r - p)[0])
        new = np.array(new)
        if np.linalg.norm(new - q, axis=1).max() > 4:
            return None
        q = new
    return q


class MarkerTracker:
    def __init__(self, camera, tags=None):
        self.camera = camera
        self.tags = tags or chevron()
        q = cv2.aruco.DetectorParameters()
        q.minMarkerPerimeterRate = 0.01
        # Tolérant : seuls nos deux identifiants comptent et la géométrie est vérifiée ensuite.
        q.errorCorrectionRate = 1.0
        q.maxErroneousBitsInBorderRate = 0.5
        self._det = cv2.aruco.ArucoDetector(DICT, q)
        self._roi = None
        self._last = None

    def _detect(self, gray, roi):
        x0, y0, x1, y1 = roi
        corners, ids, _ = self._det.detectMarkers(gray[y0:y1, x0:x1])
        if ids is None:
            return {}
        found = {}
        for i, c in zip(ids.ravel(), corners):
            c = c.reshape(4, 2) + [x0, y0]
            if int(i) in self.tags and (q := refine_quad(gray, c)) is not None:
                found[int(i)] = q
        return found

    def track(self, gray):
        """Pose de l'arme dans le repère caméra, ou None."""
        h, w = gray.shape[:2]
        found = self._detect(gray, self._roi) if self._roi else {}
        if len(found) < len(self.tags):
            full = self._detect(gray, (0, 0, w, h))
            found = full if len(full) > len(found) else found
        if not found:
            self._roi = self._last = None
            return None
        self._roi = self._around(found, w, h)
        img = np.concatenate([found[i] for i in found])
        try:
            pose = self._solve(np.concatenate([self.tags[i] for i in found]), img)
        except cv2.error:  # géométrie dégénérée
            pose = None
        self._last = pose
        return pose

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
