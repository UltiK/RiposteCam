"""Suivi du corps (MediaPipe) dans un fil séparé, pour ne jamais retarder le suivi de l'arme."""
import math
import threading
import urllib.request
from pathlib import Path

import cv2

URL = ("https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_lite/"
       "float16/latest/pose_landmarker_lite.task")
CACHE = Path.home() / ".cache" / "ripostecam" / "pose_landmarker_lite.task"
POINTS = {"nez": 0, "oreille_g": 7, "oreille_d": 8, "epaule_g": 11, "epaule_d": 12, "coude_g": 13, "coude_d": 14, "poignet_g": 15, "poignet_d": 16,
          "hanche_g": 23, "hanche_d": 24, "genou_g": 25, "genou_d": 26, "cheville_g": 27, "cheville_d": 28}


def model_path():
    if not CACHE.exists():
        CACHE.parent.mkdir(parents=True, exist_ok=True)
        tmp = CACHE.with_suffix(".part")
        urllib.request.urlretrieve(URL, tmp)
        tmp.rename(CACHE)
    return CACHE


class BodyTracker:
    def __init__(self, path=None, seen=None):
        """seen : appelé après chaque image, depuis ce fil, avec son heure et le résultat de stance()."""
        import mediapipe as mp
        from mediapipe.tasks.python import BaseOptions, vision
        self._mp = mp
        self._lm = vision.PoseLandmarker.create_from_options(vision.PoseLandmarkerOptions(
            base_options=BaseOptions(model_asset_path=str(path or model_path())),
            running_mode=vision.RunningMode.VIDEO))
        self._ts = 0
        self.points = {}        # nom -> (x, y, visibilité), coordonnées normalisées
        self.count = 0          # images analysées
        self._seen = seen
        self._frame, self._new, self._stop = None, threading.Event(), False
        self._thread = None

    def process(self, bgr):
        k = 640 / bgr.shape[1]
        rgb = cv2.cvtColor(cv2.resize(bgr, None, fx=k, fy=k, interpolation=cv2.INTER_AREA), cv2.COLOR_BGR2RGB)
        self._ts += 33
        r = self._lm.detect_for_video(self._mp.Image(self._mp.ImageFormat.SRGB, rgb), self._ts)
        lm = r.pose_landmarks[0] if r.pose_landmarks else None
        self.points = {n: (lm[i].x, lm[i].y, lm[i].visibility) for n, i in POINTS.items()} if lm else {}
        return self.points

    def hint(self, size):
        """Milieu des poignets visibles, en pixels."""
        w = [self.points[n] for n in ("poignet_g", "poignet_d") if n in self.points and self.points[n][2] > 0.4]
        if not w:
            return None
        return sum(p[0] for p in w) / len(w) * size[0], sum(p[1] for p in w) / len(w) * size[1]

    def stance(self, size):
        """(position de la tête, largeur des épaules, inclinaison des épaules en degrés, hauteur de la tête, largeur du visage), en largeurs d'image sauf l'angle ;
        None si la tête n'est pas vue. La position augmente vers la droite du tireur, la hauteur vers le haut ; prises entre les oreilles, elles
        ne changent pas s'il tourne la tête. Le visage, d'une oreille à l'autre, dit s'il s'approche, même quand ses épaules tournent. Épaules hors de l'image, quand il est accroupi : largeur et inclinaison nulles."""
        p = self.points
        if not p or p["nez"][2] < 0.5 or not 0 <= p["nez"][1] <= 1:
            return None
        tall = size[1] / size[0]
        x, y = 0.5 - (p["oreille_g"][0] + p["oreille_d"][0]) / 2, (0.5 - (p["oreille_g"][1] + p["oreille_d"][1]) / 2) * tall
        face = math.hypot(p["oreille_g"][0] - p["oreille_d"][0], (p["oreille_g"][1] - p["oreille_d"][1]) * tall)
        if min(p[n][2] for n in ("epaule_g", "epaule_d")) < 0.5:
            return x, 0.0, 0.0, y, face
        dx, dy = p["epaule_g"][0] - p["epaule_d"][0], (p["epaule_g"][1] - p["epaule_d"][1]) * tall
        return x, math.hypot(dx, dy), math.degrees(math.atan2(dy, dx)), y, face

    def start(self):
        def loop():
            while not self._stop:
                if self._new.wait(0.2):
                    self._new.clear()
                    img, t = self._frame
                    self.process(img)
                    self.count += 1
                    if self._seen:
                        self._seen(t, self.stance((img.shape[1], img.shape[0])))
        self._thread = threading.Thread(target=loop, daemon=True)
        self._thread.start()

    def submit(self, bgr, t=0.0):
        self._frame = bgr, t
        self._new.set()

    def stop(self):
        self._stop = True
        if self._thread:
            self._thread.join(1)
        self._lm.close()
