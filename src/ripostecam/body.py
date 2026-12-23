"""Suivi du corps (MediaPipe) dans un fil séparé, pour ne jamais retarder le suivi de l'arme."""
import threading
import urllib.request
from pathlib import Path

import cv2

URL = ("https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_lite/"
       "float16/latest/pose_landmarker_lite.task")
CACHE = Path.home() / ".cache" / "ripostecam" / "pose_landmarker_lite.task"
POINTS = {"nez": 0, "epaule_g": 11, "epaule_d": 12, "coude_g": 13, "coude_d": 14, "poignet_g": 15, "poignet_d": 16,
          "hanche_g": 23, "hanche_d": 24, "genou_g": 25, "genou_d": 26, "cheville_g": 27, "cheville_d": 28}


def model_path():
    if not CACHE.exists():
        CACHE.parent.mkdir(parents=True, exist_ok=True)
        tmp = CACHE.with_suffix(".part")
        urllib.request.urlretrieve(URL, tmp)
        tmp.rename(CACHE)
    return CACHE


class BodyTracker:
    def __init__(self, path=None):
        import mediapipe as mp
        from mediapipe.tasks.python import BaseOptions, vision
        self._mp = mp
        self._lm = vision.PoseLandmarker.create_from_options(vision.PoseLandmarkerOptions(
            base_options=BaseOptions(model_asset_path=str(path or model_path())),
            running_mode=vision.RunningMode.VIDEO))
        self._ts = 0
        self.points = {}        # nom -> (x, y, visibilité), coordonnées normalisées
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

    def start(self):
        def loop():
            while not self._stop:
                if self._new.wait(0.2):
                    self._new.clear()
                    self.process(self._frame)
        self._thread = threading.Thread(target=loop, daemon=True)
        self._thread.start()

    def submit(self, bgr):
        self._frame = bgr
        self._new.set()

    def stop(self):
        self._stop = True
        if self._thread:
            self._thread.join(1)
        self._lm.close()
