"""Mesure le délai écran + caméra : pointez la caméra vers l'écran, la fenêtre clignote.

Usage : python tools/measure_latency.py --camera 0 --fps 60
"""
import argparse
import random
import time

import cv2
import numpy as np


def measure(show, read, n=30, timeout=1.0, clock=time.monotonic, pause=lambda: random.uniform(0.25, 0.5)):
    """show(bool) affiche noir/blanc ; read() renvoie la luminosité de l'image suivante. Délais en s."""
    def settle(state, seconds):
        show(state)
        end, v = clock() + seconds, []
        while clock() < end:
            v.append(read())
        return float(np.median(v[len(v) // 2:]))

    dark, bright = settle(False, 1.0), settle(True, 1.0)
    if bright - dark < 15:
        raise SystemExit("La caméra ne voit pas la fenêtre clignoter : rapprochez-la ou bloquez l'exposition.")
    mid, delays = (dark + bright) / 2, []
    for _ in range(n):
        settle(False, pause())
        t0 = clock()
        show(True)
        while clock() - t0 < timeout:
            if read() > mid:
                delays.append(clock() - t0)
                break
    return delays


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--camera", type=int, default=0)
    a.add_argument("--fps", type=int, default=60)
    a.add_argument("--width", type=int, default=1280)
    a.add_argument("--height", type=int, default=720)
    a = a.parse_args()
    cap = cv2.VideoCapture(a.camera)
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, a.width)
    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, a.height)
    cap.set(cv2.CAP_PROP_FPS, a.fps)
    if not cap.isOpened():
        raise SystemExit("Caméra inaccessible : vérifiez l'autorisation Caméra de votre terminal.")
    frames = []

    def read():
        ok, img = cap.read()
        if not ok:
            raise SystemExit("La caméra ne renvoie plus d'image.")
        frames.append(time.monotonic())
        h, w = img.shape[:2]
        return float(img[h // 3:2 * h // 3, w // 3:2 * w // 3].mean())

    def show(on):
        cv2.imshow("latence", np.full((600, 800), 255 if on else 0, np.uint8))
        cv2.waitKey(1)

    d = 1000 * np.array(measure(show, read))
    if len(d) == 0:
        raise SystemExit("Aucun clignotement détecté.")
    size = f"{int(cap.get(3))}x{int(cap.get(4))}"
    print(f"{size}, {1 / np.median(np.diff(frames)):.0f} images/s réelles")
    print(f"délai écran + caméra : médiane {np.median(d):.0f} ms, p95 {np.percentile(d, 95):.0f} ms ({len(d)}/30)")


if __name__ == "__main__":
    main()
