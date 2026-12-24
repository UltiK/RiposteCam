"""Compare plusieurs façons d'ouvrir la caméra choisie dans le jeu. Écrit data/mesure_camera.json. Aucune image n'est gardée."""
import json
import subprocess
import sys
import threading
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
OUT = HERE / "mesure_camera.json"
SIZE = 1920, 1080
WAYS = {"ordinaire": "comme avant", "actuel": "version de main", "apres": "mode choisi en dernier", "verrou": "idem, réglages verrouillés",
        "avant": "mode choisi et verrouillé avant l'ouverture", "natif": "sans OpenCV", "calcul": "temps de calcul"}


def target():
    from ripostecam import devices
    from ripostecam.config import Config
    cfg = Config.load(ROOT / "config.json")
    found = devices.cameras()
    cam = next((c for c in found if c["name"] == cfg.camera_wanted), found[0])
    if sys.platform != "darwin":
        return cfg, cam, None
    import AVFoundation as A
    dev = next(d for d in A.AVCaptureDevice.devicesWithMediaType_(A.AVMediaTypeVideo) if devices.clean(d.localizedName()) == cam["name"])
    return cfg, cam, dev


def state(dev):
    import CoreMedia as C
    f = dev.activeFormat()
    d = C.CMVideoFormatDescriptionGetDimensions(f.formatDescription())
    lo, hi = (C.CMTimeGetSeconds(x) for x in (dev.activeVideoMinFrameDuration(), dev.activeVideoMaxFrameDuration()))
    return f"{d.width}x{d.height}, mode {max(r.maxFrameRate() for r in f.videoSupportedFrameRateRanges()):.0f}, durées {1000 * lo:.1f}-{1000 * hi:.1f} ms"


def fast(dev, hold):
    import CoreMedia as C

    def fits(f):
        d = C.CMVideoFormatDescriptionGetDimensions(f.formatDescription())
        return (d.width, d.height) == SIZE
    best = max(filter(fits, dev.formats()), key=lambda f: max(r.maxFrameRate() for r in f.videoSupportedFrameRateRanges()))
    ok = dev.lockForConfiguration_(None)[0]
    dev.setActiveFormat_(best)
    r = max(best.videoSupportedFrameRateRanges(), key=lambda r: r.maxFrameRate())
    dev.setActiveVideoMinFrameDuration_(r.minFrameDuration())
    dev.setActiveVideoMaxFrameDuration_(r.minFrameDuration())
    if not hold:
        dev.unlockForConfiguration()
    return ok


def rate(t):
    import numpy as np
    if len(t) < 5:
        return {"images_s": 0, "images": len(t)}
    d = 1000 * np.diff(t)
    return {"images_s": round(1000 / d.mean(), 1), "mediane_ms": round(float(np.median(d)), 1), "p95_ms": round(float(np.percentile(d, 95)), 1)}


def native(dev):
    import ctypes

    import AVFoundation as A
    import objc
    t = []

    class Count(A.NSObject):
        def captureOutput_didOutputSampleBuffer_fromConnection_(self, output, sample, connection):
            t.append(time.monotonic())
    lib = ctypes.CDLL(None)
    lib.dispatch_queue_create.restype = ctypes.c_void_p
    lib.dispatch_queue_create.argtypes = [ctypes.c_char_p, ctypes.c_void_p]
    queue = objc.objc_object(c_void_p=lib.dispatch_queue_create(b"mesure", None))
    session, out, count = A.AVCaptureSession.alloc().init(), A.AVCaptureVideoDataOutput.alloc().init(), Count.alloc().init()
    entry, error = A.AVCaptureDeviceInput.deviceInputWithDevice_error_(dev, None)
    if entry is None:
        raise OSError(str(error))
    session.addInput_(entry)
    out.setSampleBufferDelegate_queue_(count, queue)
    session.addOutput_(out)
    fast(dev, True)
    session.startRunning()
    dev.unlockForConfiguration()
    time.sleep(3)
    t.clear()
    time.sleep(4)
    r = rate(list(t)) | {"etat": state(dev), "preset": str(session.sessionPreset())}
    session.stopRunning()
    return r


def compute(cfg, cap):
    """Temps de calcul du suivi, seul puis avec celui du corps, et cadence lue en même temps."""
    import numpy as np

    from ripostecam.engine import Engine
    r = {}
    eng, body = Engine(cfg, lambda m: None), None
    for name in ("seul", "avec_corps"):
        if name == "avec_corps":
            try:
                from ripostecam.body import BodyTracker
                body = BodyTracker(seen=eng.stance)
                body.start()
            except Exception as e:
                body, r["corps"] = None, str(e)[:200]
        latest, stop, reads = [], threading.Event(), []

        def loop():
            while not stop.is_set():
                ok, img = cap.read()
                if ok:
                    reads.append(time.monotonic())
                    latest[:] = [img]
        th = threading.Thread(target=loop, daemon=True)
        th.start()
        spent, end = [], time.monotonic() + 5
        while time.monotonic() < end:
            if not latest:
                time.sleep(.001)
                continue
            img = latest.pop()
            a = time.perf_counter()
            eng.frame(img, time.monotonic(), None)
            spent.append(time.perf_counter() - a)
            if body:
                body.submit(img, time.monotonic())
        stop.set()
        th.join(2)
        r[name] = {"traitees_s": len(spent) / 5, "lues": rate(reads), "calcul_ms": [round(1000 * float(np.percentile(spent, p)), 1) for p in (50, 95)],
                   "vu": str(eng.seen)}
    if body:
        body.stop()
    return r


def one(way):
    import cv2
    cfg, cam, dev = target()
    if way == "natif":
        return native(dev)
    notes = {}
    if way == "avant":
        notes["pris"] = bool(fast(dev, True))
    cap = cv2.VideoCapture(cam["index"])
    if dev is not None:
        notes["ouverte"] = state(dev)
    if way == "actuel":
        from ripostecam.camera import quicken
        notes["change"] = quicken(cam["index"], SIZE, 60)
        notes["mode"] = state(dev)
    sets = [cap.set(p, v) for p, v in ((cv2.CAP_PROP_FRAME_WIDTH, SIZE[0]), (cv2.CAP_PROP_FRAME_HEIGHT, SIZE[1]), (cv2.CAP_PROP_FPS, 60))]
    notes["reglee"] = sets, state(dev) if dev is not None else ""
    if dev is not None and way in ("apres", "verrou", "calcul"):
        fast(dev, way != "apres")
        notes["mode"] = state(dev)
    end, t, img = time.monotonic() + 8, [], None
    while time.monotonic() < end and len(t) < 20:
        ok, img = cap.read()
        t += [time.monotonic()] if ok else []
    if not t:
        raise OSError("aucune image")
    if way == "calcul":
        notes |= compute(cfg, cap)
    else:
        t, end = [], time.monotonic() + 4
        while time.monotonic() < end:
            ok, img = cap.read()
            t += [time.monotonic()] if ok else []
        notes |= rate(t) | {"taille": None if img is None else img.shape[:2], "clarte": None if img is None else round(float(img[::20, ::20].mean()))}
    if dev is not None:
        notes["fin"] = state(dev)
    cap.release()
    return notes


def main():
    if len(sys.argv) > 1:
        try:
            r = one(sys.argv[1])
        except Exception as e:
            r = {"erreur": f"{type(e).__name__}: {e}"}
        print("RESULTAT" + json.dumps(r, default=str))
        return
    results = {}
    for way, what in WAYS.items():
        print(f"{what}...", end=" ", flush=True)
        try:
            p = subprocess.run([sys.executable, __file__, way], capture_output=True, text=True, timeout=45, cwd=ROOT)
            line = [x for x in p.stdout.splitlines() if x.startswith("RESULTAT")]
            r = json.loads(line[-1][8:]) if line else {"erreur": (p.stderr or p.stdout)[-800:]}
        except subprocess.TimeoutExpired:
            r = {"erreur": "trop long"}
        results[way] = r
        OUT.write_text(json.dumps(results, ensure_ascii=False, indent=1))
        print(r.get("erreur", "").splitlines()[-1] if r.get("erreur") else
              f"{r['images_s']} images/s" if "images_s" in r else f"{r['avec_corps']['traitees_s']:.0f} images/s traitées")
        time.sleep(1.5)
    print("\nC'est fini. Dites-le à Claude : il lira les résultats.")


if __name__ == "__main__":
    main()
