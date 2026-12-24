"""Suivi de l'arme par marqueurs ArUco en V.

Le carton plié n'est pas rigide : d'une séance à l'autre, l'angle entre les deux faces varie de plusieurs degrés, assez pour
rendre la pose incohérente. Il est donc estimé en continu, avec la distance des marqueurs à l'arête.
"""
import cv2
import numpy as np

from .geometry import Pose
from .weapon import DICT, tags_for

MAX_REPROJ_PX = 3.0
MAX_REPROJ_PART = 0.03      # idem, en part du côté d'un marqueur : de près, le même défaut compte plus de pixels
CORNER_PX = 0.5             # précision d'un coin
BLURRED_PX = 1.5            # écart au-delà duquel une image n'apprend rien sur la planche
DOUBT = np.array([6.0, 1.0]) ** 2           # variances de départ : pli en degrés, marge en mm
DRIFT = np.array([0.03, 0.003]) ** 2        # et ce qu'elles regagnent à chaque image
LIMITS = np.array([[60.0, 3.0], [130.0, 14.0]])
TOWARDS, AWAY = 40.0, 50.0  # degrés entre le canon et la caméra : un seul marqueur laisse deux poses, on garde celle qui vise l'écran
ALIKE = 0.6                 # ressemblance exigée d'un marqueur trop flou pour être lu, 1 au mieux
PATTERN = {}                # image de chaque marqueur, pour cette comparaison


def refine_quad(gray, quad, passes=2, widest=3.0):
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
            half = float(np.clip(0.09 * side, 1.5, widest))  # rester dans la bordure blanche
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
        if np.linalg.norm(new - q, axis=1).max() > 4 * widest / 3:
            return None
        q = new
    return q


def alike(gray, quad, i):
    """Ressemblance entre l'image et le marqueur i à cet endroit : corrélation, de -1 à 1."""
    n = 24
    if i not in PATTERN:
        PATTERN[i] = cv2.GaussianBlur(cv2.resize(cv2.aruco.generateImageMarker(DICT, i, 240), (n, n), interpolation=cv2.INTER_AREA), (0, 0), 1.5)
    H = cv2.getPerspectiveTransform(np.float32([[0, 0], [n, 0], [n, n], [0, n]]) - 0.5, np.float32(quad))
    seen = cv2.warpPerspective(gray, H, (n, n), flags=cv2.INTER_LINEAR | cv2.WARP_INVERSE_MAP)
    return np.corrcoef(seen.ravel(), PATTERN[i].ravel())[0, 1] if np.ptp(seen) else 0.0


def off_camera(pose):
    """Degrés entre le canon et la direction de la caméra."""
    return np.degrees(np.arccos(np.clip(-pose.R[:, 2] @ pose.t / np.linalg.norm(pose.t), -1, 1)))


class MarkerTracker:
    def __init__(self, camera, fold_deg=90.0, margin_mm=6.0):
        self.camera = camera
        self.shape = np.array([fold_deg, margin_mm])     # pli et marge de la planche
        self.tags = tags_for(*self.shape)
        self._var = np.diag(DOUBT)
        q = cv2.aruco.DetectorParameters()
        q.minMarkerPerimeterRate = 0.01
        # Tolérant : seuls nos deux identifiants comptent et la géométrie est vérifiée ensuite.
        q.errorCorrectionRate = 1.0
        q.maxErroneousBitsInBorderRate = 0.5
        self._det = cv2.aruco.ArucoDetector(DICT, q)
        self.found = {}          # coins lus sur la dernière image, {identifiant: 4 points}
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
        if len(found) == 1 < len(self.tags):
            found = self._complete(gray, found)
        self.found = found
        if not found:
            self._roi = self._last = None
            return None
        self._roi = self._around(found, w, h)
        try:
            self._last = self.locate(found)
        except (cv2.error, np.linalg.LinAlgError):  # géométrie dégénérée
            self._last = None
        return self._last

    def _complete(self, gray, found):
        """Un marqueur lu, l'autre trop flou en plein mouvement : le premier dit où il est, on ajuste ses bords."""
        (i, img), = found.items()
        best, least = found, BLURRED_PX
        for pose in self._two(i, img):
            if off_camera(pose) > TOWARDS:
                continue
            for k in self.tags.keys() - {i}:
                q = refine_quad(gray, self.camera.project(pose.apply(self.tags[k])), 4, 6.0)
                if q is None or alike(gray, q, k) < ALIKE:
                    continue
                both = {i: img, k: q}
                err = self._solve(both, np.concatenate(list(both.values())))[1]
                if err < least:
                    best, least = both, err
        return best

    def _two(self, i, img):
        """Les deux poses de l'arme que permet un seul marqueur."""
        _, rv, tv, _ = cv2.solvePnPGeneric(self.tags[i], img, self.camera.K, self.camera.dist, flags=cv2.SOLVEPNP_IPPE)
        return [Pose.from_rvec(r, t.ravel()) for r, t in zip(rv, tv) if t[2, 0] > 0]

    def locate(self, found):
        """Pose de l'arme d'après les coins lus, {identifiant: 4 points}. Affine au passage la forme de la planche."""
        img = np.concatenate([found[i] for i in found])
        side = np.linalg.norm(img[::4] - img[1::4], axis=1).mean()
        limit = max(MAX_REPROJ_PX, MAX_REPROJ_PART * side)
        pose, err = self._solve(found, img)
        if pose is None or len(found) < 2:
            return pose if err < limit else None
        blurred = max(BLURRED_PX, 0.5 * limit)
        if err > limit:      # la planche a bougé depuis la dernière mesure : on la remesure sur cette image
            before = self.shape, self._var, self.tags
            self._var = np.diag(DOUBT)
            for _ in range(6):
                self._learn(found, img, pose, np.inf)
                pose, err = self._solve(found, img)
                if pose is None:
                    break
            if pose is None or err > blurred:      # non : c'est l'image qui est mauvaise
                self.shape, self._var, self.tags = before
                return None
        self._learn(found, img, pose, blurred)
        return pose

    def _learn(self, found, img, pose, blurred):
        """Ce qu'aucun mouvement de l'arme n'explique vient de la planche (filtre de Kalman sur le pli et la marge)."""
        project = lambda shape: cv2.projectPoints(np.concatenate([(t := tags_for(*shape))[i] for i in found]), pose.rvec, pose.t,
                                                  self.camera.K, self.camera.dist)
        at, jac = project(self.shape)
        r = (img - at.reshape(-1, 2)).ravel()
        step = np.array([[0.5, 0.0], [0.0, 0.1]])
        J = np.stack([(project(self.shape + d)[0] - project(self.shape - d)[0]).ravel() / (2 * d.sum()) for d in step], 1)
        move = np.linalg.qr(jac[:, :6])[0]
        r, J = r - move @ (move.T @ r), J - move @ (move.T @ J)
        rest = r - J @ np.linalg.lstsq(J, r, rcond=None)[0]
        if np.sqrt(np.mean(rest ** 2) * 2) > blurred:
            return
        self._var = np.linalg.inv(np.linalg.inv(self._var) + J.T @ J / CORNER_PX ** 2)
        self.shape = np.clip(self.shape + self._var @ (J.T @ r) / CORNER_PX ** 2, *LIMITS)
        self._var = self._var + np.diag(DRIFT)
        self.tags = tags_for(*self.shape)

    @staticmethod
    def _around(found, w, h):
        img = np.concatenate(list(found.values()))
        lo, hi = img.min(0), img.max(0)
        pad = max(30.0, 0.5 * (hi - lo).max())
        return (int(max(0, lo[0] - pad)), int(max(0, lo[1] - pad)),
                int(min(w, hi[0] + pad)), int(min(h, hi[1] + pad)))

    def _solve(self, found, img):
        """Meilleure pose et son écart en pixels, pour la forme actuelle de la planche."""
        obj = np.concatenate([self.tags[i] for i in found])
        K, D = self.camera.K, self.camera.dist
        starts = []
        if self._last is not None:
            starts.append((self._last.rvec, self._last.t))
        if len(obj) == 4:
            # Un seul marqueur : deux solutions possibles, départagées par la pose précédente.
            two = self._two(next(iter(found)), img)
            if not starts:
                off = [off_camera(p) for p in two]
                two = [p for p, a in zip(two, off) if a < TOWARDS]
                if len(two) != 1 or max(off) < AWAY:
                    return None, np.inf  # ambigu : on attend de voir les deux marqueurs
            starts += [(p.rvec, p.t) for p in two]
        else:
            _, rv, tv, _ = cv2.solvePnPGeneric(obj, img, K, D, flags=cv2.SOLVEPNP_SQPNP)
            starts += [(r.ravel(), t.ravel()) for r, t in zip(rv, tv)]
        best, cost = (None, np.inf), np.inf
        for r, t in starts:
            r, t = cv2.solvePnPRefineLM(obj, img, K, D, np.array(r, float).reshape(3, 1),
                                        np.array(t, float).reshape(3, 1))
            err = np.sqrt(np.mean(np.sum((cv2.projectPoints(obj, r, t, K, D)[0].reshape(-1, 2) - img) ** 2, 1)))
            jump = 0.0
            if len(obj) == 4 and self._last is not None:
                jump = np.linalg.norm(Pose.from_rvec(r, t).R - self._last.R)
            if t[2, 0] > 0 and err + jump < cost:
                best, cost = (Pose.from_rvec(r, t), err), err + jump
        return best
