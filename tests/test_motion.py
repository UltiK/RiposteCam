"""Mesures de l'écran de débogage : flou, temps de pose, pertes."""
import cv2
import numpy as np
import pytest

from ripostecam.config import Config
from ripostecam.engine import Engine
from ripostecam.geometry import Camera, aim_pose, camera_in_screen
from ripostecam.marker import MarkerTracker
from ripostecam.motion import Motion
from ripostecam.weapon import chevron
from scene import render

CAM, SCREEN = Camera.from_fov(1920, 1080, 70), camera_in_screen((0, -0.15, 0), 5)
SQUARE = np.array([[0, 0], [90, 0], [90, 90], [0, 90]], float)
GRAY = np.zeros((1080, 1920), np.uint8)


@pytest.mark.parametrize("exposure", [1 / 100, 1 / 250])
def test_temps_de_pose(exposure):
    """L'arme va et vient de 12 cm ; chaque image s'étale sur son trajet pendant la pose."""
    rng, tracker, motion = np.random.default_rng(3), MarkerTracker(CAM), Motion()
    pose = lambda t: SCREEN.inv() @ aim_pose((.05 + .12 * np.sin(6 * t), .05 + .04 * np.sin(6 * t), -.9), (0, 0))
    for i in range(32):
        t = i / 60
        img = render(CAM, pose(t), chevron(), rng, noise=2)
        a, b = (CAM.project(pose(u).apply(chevron()[0])).mean(0) for u in (t - exposure / 2, t + exposure / 2))
        n = int(np.linalg.norm(b - a)) + 3 | 1
        kernel = np.zeros((n, n), np.float32)
        for k in np.linspace(-.5, .5, 200):
            x, y = np.round(n // 2 + k * (b - a)).astype(int)
            kernel[y, x] += 1 / 200
        img = cv2.filter2D(img, -1, kernel)
        found = tracker.track(img)
        motion.image(t + rng.normal(0, .0015), img, tracker.found, found is not None)
    r = motion.report()
    print(f"vrai 1/{1 / exposure:.0f} s, mesuré 1/{1 / r['exposure']:.0f} s, flou {r['blur']} px")
    assert r["exposure"] == pytest.approx(exposure, rel=.25) and r["lost"] == 0


def lost(motion, *steps):
    """steps : (images, vue, coin de l'arme)."""
    i = 0
    for n, seen, at in steps:
        for _ in range(n):
            motion.image(i / 60, GRAY, {0: SQUARE + at} if seen else {}, seen)
            i += 1
    return motion.report()


def test_pertes():
    middle, side = (900, 500), (5, 500)
    r = lost(Motion(), (50, True, middle), (6, False, 0), (44, True, middle))
    assert r["lost"] == .06 and r["hole"] == pytest.approx(7 / 60, abs=.001)
    assert lost(Motion(), (30, True, middle), (60, False, 0), (30, True, middle))["lost"] == 0      # arme baissée une seconde
    assert lost(Motion(), (30, True, side), (6, False, 0), (30, True, middle))["lost"] == 0          # sortie de l'image
    m = Motion()
    lost(m, (50, True, middle), (6, False, 0), (4, True, middle))
    m.image(60, GRAY, {0: SQUARE + middle}, True)
    assert m.report() == {}      # écran de débogage rouvert : nouveau bilan


def test_mesure_seulement_si_on_regarde():
    eng = Engine(Config(width=1920, height=1080, mode="marqueurs"), photo=False)
    img = cv2.cvtColor(render(CAM, SCREEN.inv() @ aim_pose((.05, .05, -.9), (0, 0)), chevron(), np.random.default_rng(1)), cv2.COLOR_GRAY2BGR)
    eng.frame(img, 1.0)
    assert eng.view()["motion"] == {}
    eng.watched = True
    for t in (1.02, 1.04):
        eng.frame(img, t)
    assert eng.view()["motion"].keys() == {"blur", "lost", "hole"}
    eng.command({"cmd": "motion"})
    assert eng.view()["motion"] == {}
