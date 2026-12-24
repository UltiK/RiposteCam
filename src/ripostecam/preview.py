"""Ce que voit la caméra et ce que le suivi en tire, pour l'écran de débogage du jeu. Tout reste sur l'ordinateur.

Un paquet : numéro d'image, morceau, nombre de morceaux, puis un bout de [longueur du JSON][JSON][JPEG]. macOS refuse les paquets de
plus de 9 Ko.
"""
import json
import struct
import threading
import time

import cv2

PART = 8000           # octets
WIDEST = 640          # pixels
EVERY = 1 / 20        # s
KEPT = 2.0            # s sans nouvelle demande du jeu, et l'envoi s'arrête


def parts(number, img, info):
    k = WIDEST / max(img.shape[:2])
    small = cv2.resize(img, None, fx=k, fy=k, interpolation=cv2.INTER_AREA) if k < 1 else img
    text = json.dumps(info).encode()
    blob = struct.pack("<I", len(text)) + text + cv2.imencode(".jpg", small, [cv2.IMWRITE_JPEG_QUALITY, 70])[1].tobytes()
    cuts = range(0, len(blob), PART)
    return [struct.pack("<HBB", number & 0xFFFF, i, len(cuts)) + blob[at:at + PART] for i, at in enumerate(cuts)]


class Preview:
    def __init__(self, send):
        self._send = send
        self._until = self._last = -1e9
        self._new, self._job, self._stop, self._number = threading.Event(), None, False, 0
        self._thread = threading.Thread(target=self._loop, daemon=True)
        self._thread.start()

    def ask(self):
        self._until = time.monotonic() + KEPT

    @property
    def wanted(self):
        return time.monotonic() < self._until

    def due(self):
        return self.wanted and time.monotonic() - self._last >= EVERY

    def submit(self, img, info):
        self._last = time.monotonic()
        self._job = img, info
        self._new.set()

    def _loop(self):
        while not self._stop:
            if self._new.wait(0.2):
                self._new.clear()
                self._number += 1
                try:
                    for p in parts(self._number, *self._job):
                        self._send(p)
                except OSError:      # fermeture en cours
                    pass

    def stop(self):
        self._stop = True
        self._thread.join(1)
