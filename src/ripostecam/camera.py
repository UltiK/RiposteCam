"""Caméra en cours : ouverture par nom, image remise droite, changement sans arrêter le suivi."""
import sys
import threading
import time

import cv2

TURNS = {90: cv2.ROTATE_90_CLOCKWISE, 180: cv2.ROTATE_180, 270: cv2.ROTATE_90_COUNTERCLOCKWISE}


def quicken(index, fps):
    """Mac : met la caméra dans son mode à « fps » images/s, à taille égale. Vrai si le mode a changé.

    OpenCV ne choisit pas le mode : macOS prend souvent celui à 30 images/s, même si le même existe à 60, et la cadence demandée s'y limite.
    À appeler après tous les réglages d'OpenCV : changer la taille fait revenir macOS au mode à 30.
    """
    if sys.platform != "darwin":
        return False
    try:
        import AVFoundation
        import CoreMedia
        from cv2_enumerate_cameras import enumerate_cameras
        path = next(c.path for c in enumerate_cameras(cv2.CAP_AVFOUNDATION) if c.index % 100 == index)
        device = AVFoundation.AVCaptureDevice.deviceWithUniqueID_(path)

        def size(f):
            d = CoreMedia.CMVideoFormatDescriptionGetDimensions(f.formatDescription())
            return d.width, d.height

        def quickest(f):
            return max(f.videoSupportedFrameRateRanges(), key=lambda r: r.maxFrameRate())

        def rate(f):
            return min(fps, round(quickest(f).maxFrameRate()))
        now = device.activeFormat()
        best = max((f for f in device.formats() if size(f) == size(now)), key=rate)
        if rate(best) <= rate(now) or not device.lockForConfiguration_(None)[0]:
            return False
        try:
            device.setActiveFormat_(best)
            r = quickest(best)
            each = r.minFrameDuration() if r.maxFrameRate() < fps + 1 else CoreMedia.CMTimeMake(1, fps)
            device.setActiveVideoMinFrameDuration_(each)
            device.setActiveVideoMaxFrameDuration_(each)
        finally:
            device.unlockForConfiguration()
        return True
    except Exception:      # un mode de moins, mais la caméra marche
        return False


class Source:
    def __init__(self, index, name, size, fps, rotation=0, unnamed=False):
        self.index, self.name, self.rotation, self.unnamed = index, name, rotation, unnamed
        ok, img = self._open(size, fps, True)
        if not ok:
            self.release()
            raise OSError(name)
        self.size = img.shape[1], img.shape[0]

    def _open(self, size, fps, quick):
        self._cap = cv2.VideoCapture(self.index)
        self._cap.set(cv2.CAP_PROP_FRAME_WIDTH, max(size))      # toujours en paysage : c'est « rotation » qui redresse ensuite
        self._cap.set(cv2.CAP_PROP_FRAME_HEIGHT, min(size))
        self._cap.set(cv2.CAP_PROP_FPS, fps)
        changed = quick and quicken(self.index, fps)
        got = self.read()
        if changed and not got[0]:      # changer de mode peut l'arrêter un instant
            end = time.monotonic() + 4
            while not got[0] and time.monotonic() < end:
                time.sleep(.05)
                got = self.read()
            if not got[0]:
                self.release()
                return self._open(size, fps, False)
        return got

    def read(self):
        ok, img = self._cap.read()
        if ok and self.rotation:
            img = cv2.rotate(img, TURNS[self.rotation])
        return ok, img

    def release(self):
        self._cap.release()


def connect(cfg, found, wanted=None):
    """Ouvre la caméra « wanted ». Sans elle : celle de la ligne de commande, ou celle choisie dans le jeu, à défaut une autre qui répond."""
    numbered = lambda i: {"index": i, "name": f"Caméra {i}", "unnamed": True}
    if wanted is not None:
        order = [c for c in found if c["name"] == wanted]
    elif cfg.asked_camera is not None:
        order = [c for c in found if c["index"] == cfg.asked_camera] or [numbered(cfg.asked_camera)]
    else:
        order = sorted(found or [numbered(cfg.camera)], key=lambda c: (c["name"] != cfg.camera_wanted, c["index"] != cfg.camera))
    for c in order:
        own = cfg.settings_of("" if c.get("unnamed") else c["name"], c["index"])
        try:
            return Source(c["index"], c["name"], cfg.asked_size or (own["width"], own["height"]), cfg.fps, own["rotation"], c.get("unnamed", False))
        except OSError:
            pass
    raise OSError("caméra inaccessible")


def adopt(cfg, source):
    """Reprend les réglages de cette caméra : champ, calibrations, sens de l'image."""
    if not source.unnamed:
        cfg.use_camera(source.name, source.index)
        if cfg.asked_camera is not None:
            cfg.camera_wanted = source.name
    cfg.camera = source.index
    for k, v in cfg.asked.items():
        setattr(cfg, k, v)
    cfg.asked, cfg.asked_camera = {}, None      # ne valent que pour l'ouverture
    source.rotation = cfg.rotation
    cfg.fit(*source.size)


class Eye:
    """Lit la caméra dans son propre fil et ne garde que la dernière image : aucune file d'attente, donc aucun retard accumulé."""

    def __init__(self, cfg, source, wake):
        self.cfg, self.wake = cfg, wake
        self.problem = ""           # à montrer au joueur
        self.opening = False
        self.lost = False           # la caméra ne répond plus
        self._lock, self._latest, self._ready = threading.Lock(), None, None
        self.start(source)

    def start(self, source):
        self.source, self.lost, stop = source, False, threading.Event()
        self._stop = stop

        def loop():
            while not stop.is_set():
                ok, img = source.read()
                if not ok:
                    self.lost = not stop.is_set()
                    self.wake.set()
                    break
                with self._lock:
                    if not stop.is_set():
                        self._latest = img, time.monotonic() - self.cfg.camera_delay_ms / 1000
                self.wake.set()

        self._thread = threading.Thread(target=loop, daemon=True)
        self._thread.start()

    def take(self):
        """(image, instant) si une nouvelle image est arrivée, sinon None."""
        with self._lock:
            got, self._latest = self._latest, None
        return got

    def close(self):
        if self.source is None:
            return
        self._stop.set()
        self._thread.join(3)
        self.take()
        self.source.release()
        self.source = None

    def change(self, wanted, found):
        """Ouvre une autre caméra, sans attendre : un iPhone met une à trois secondes. ready() dit quand c'est fait."""
        before = self.source.name if self.source else None
        self.close()
        self.opening, self.lost = True, False

        def work():
            source = None
            for name in dict.fromkeys((wanted, before or wanted)):
                try:
                    source = connect(self.cfg, found, name)
                    break
                except OSError:
                    self.problem = f"{wanted} ne répond pas"
            if source and source.name == wanted:
                self.problem = ""
            self._ready, self.lost, self.opening = source, source is None, False
            self.wake.set()

        threading.Thread(target=work, daemon=True).start()

    def ready(self):
        """La caméra qui vient de s'ouvrir, une seule fois ; à passer à start()."""
        source, self._ready = self._ready, None
        return source

    def turn(self, degrees):
        self.source.rotation = degrees
        self.take()
