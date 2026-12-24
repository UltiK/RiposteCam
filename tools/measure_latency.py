"""Mesure le délai écran + caméra : pointez la caméra vers l'écran, ou vers un miroir pour une webcam intégrée.

Usage : .venv/bin/python tools/measure_latency.py --camera 0 --fps 60
"""
import argparse
import random
import time

import cv2
import numpy as np

from ripostecam.camera import quicken

WINDOW = "latence"
SMALL = 160, 90


class Unseen(Exception):
    """La caméra ne voit pas l'écran changer."""


def pattern(on, size=(1280, 720)):
    """Moitié noire, moitié blanche, qui s'échangent : la lumière totale ne change pas, l'exposition automatique ne corrige donc rien."""
    v = np.zeros((size[1], size[0]), np.uint8)
    half = size[0] // 2
    v[:, half:] = 255 if on else 0
    v[:, :half] = 0 if on else 255
    return v


def measure(show, read, n=30, timeout=1.0, clock=time.monotonic, pause=lambda: random.uniform(0.25, 0.5)):
    """show(bool) échange les moitiés de l'écran ; read() renvoie l'image suivante, petite et grise. Délais en s."""
    def settle(state, seconds):
        show(state)
        end, v = clock() + seconds, []
        while clock() < end:
            v.append(np.asarray(read(), float))
        return np.mean(v[len(v) // 2:], 0)

    a, b = settle(False, 1.0), settle(True, 1.0)
    d = b - a
    d[abs(d) < 10] = 0                      # ne garde que les endroits où l'écran se voit, où qu'il soit dans l'image
    if np.count_nonzero(d) < 0.01 * d.size:
        raise Unseen
    level = lambda img: float(((img - a) * d).sum() / (d * d).sum())      # 0 : premier état, 1 : second
    if level(settle(False, 0.8)) > 0.3 or level(settle(True, 0.8)) < 0.7:      # un simple mouvement ne se répète pas
        raise Unseen
    delays = []
    for _ in range(n):
        settle(False, pause())
        t0 = clock()
        show(True)
        while clock() - t0 < timeout:
            if level(np.asarray(read(), float)) > 0.5:
                delays.append(clock() - t0)
                break
    return delays


def aim(read, message):
    """Montre ce que voit la caméra jusqu'à ce que l'utilisateur appuie sur Espace."""
    while True:
        img = read()
        v = np.zeros((720, 1280, 3), np.uint8)
        k = min(900 / img.shape[1], 500 / img.shape[0])
        img = cv2.resize(img, None, fx=k, fy=k)
        x = (1280 - img.shape[1]) // 2
        v[190:190 + img.shape[0], x:x + img.shape[1]] = img
        for i, line in enumerate(message):
            cv2.putText(v, line, (60, 50 + 42 * i), cv2.FONT_HERSHEY_SIMPLEX, 0.85, (255, 255, 255), 2, cv2.LINE_AA)
        cv2.imshow(WINDOW, v)
        key = cv2.waitKey(1) & 0xFF
        if key == 32:
            return
        if key == 27:
            raise SystemExit("Mesure annulée.")


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--camera", type=int, default=0)
    a.add_argument("--fps", type=int, default=60)
    a.add_argument("--width", type=int, default=1280)
    a.add_argument("--height", type=int, default=720)
    a = a.parse_args()
    cap = cv2.VideoCapture(a.camera)
    quicken(a.camera, (a.width, a.height), a.fps)
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, a.width)
    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, a.height)
    cap.set(cv2.CAP_PROP_FPS, a.fps)
    if not cap.isOpened():
        raise SystemExit("Caméra inaccessible : vérifiez son numéro et l'autorisation Caméra de votre terminal.")
    frames = []

    def frame():
        ok, img = cap.read()
        if not ok:
            raise SystemExit("La caméra ne renvoie plus d'image.")
        return img

    def read():
        img = frame()
        frames.append(time.monotonic())
        if cv2.waitKey(1) & 0xFF == 27:      # sans cet appel, macOS ne redessine pas la fenêtre
            raise SystemExit("Mesure annulée.")
        return cv2.cvtColor(cv2.resize(img, SMALL, interpolation=cv2.INTER_AREA), cv2.COLOR_BGR2GRAY)

    def show(on):
        cv2.imshow(WINDOW, pattern(on))
        cv2.waitKey(1)

    cv2.namedWindow(WINDOW, cv2.WINDOW_NORMAL)
    cv2.setWindowProperty(WINDOW, cv2.WND_PROP_FULLSCREEN, cv2.WINDOW_FULLSCREEN)
    message = [f"Camera {a.camera} : voici ce qu'elle voit.",
               "Pointez-la vers cet ecran (webcam du Mac : tenez un miroir devant).",
               "Puis Espace, sans plus rien bouger. Echap : arreter."]
    try:
        while True:
            aim(frame, message)
            size = frame().shape[1::-1]
            frames.clear()
            try:
                d = 1000 * np.array(measure(show, read))
                break
            except Unseen:
                message[0] = "L'ecran n'a pas ete vu : rapprochez-le, evitez les reflets, ne bougez plus."
    finally:
        cap.release()
        cv2.destroyAllWindows()
    if len(d) == 0:
        raise SystemExit("Aucun changement détecté.")
    print(f"Caméra {a.camera} : {size[0]}x{size[1]}, {1 / np.median(np.diff(frames)):.0f} images/s réelles")
    print(f"délai écran + caméra : médiane {np.median(d):.0f} ms, p95 {np.percentile(d, 95):.0f} ms ({len(d)}/30)")


if __name__ == "__main__":
    main()
