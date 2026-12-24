import sys
from pathlib import Path

import numpy as np
import pytest

sys.path.insert(0, str(Path(__file__).parents[1] / "tools"))
from measure_latency import SMALL, Unseen, measure, pattern


def camera(scene, delay=0.070):
    """Caméra simulée à 60 images/s : scene(état, instant, hasard) donne l'image."""
    now, changes, rng = [0.0], [(-9.0, False)], np.random.default_rng(0)

    def read():
        now[0] += 1 / 60
        state = [s for t, s in changes if t <= now[0] - delay][-1]
        return np.clip(scene(state, now[0], rng) + rng.normal(0, 3, SMALL[::-1]), 0, 255)

    return measure(lambda s: changes.append((now[0], s)), read, clock=lambda: now[0], pause=lambda: 0.3)


def screen(state, width=40, height=24, mirror=False):
    """Écran petit et décentré dans l'image, comme vu de loin ou dans un miroir."""
    v = np.full(SMALL[::-1], 90.0)
    p = 20 + 0.7 * pattern(state, (width, height))
    v[8:8 + height, 100:100 + width] = p[:, ::-1] if mirror else p
    return v


@pytest.mark.parametrize("mirror", [False, True])
def test_retrouve_un_delai_connu(mirror):
    d = camera(lambda s, t, r: screen(s, mirror=mirror))
    assert len(d) == 30 and all(0.070 <= x <= 0.070 + 1 / 60 + 1e-6 for x in d)


def test_exposition_automatique():
    def scene(s, t, r):      # la luminosité moyenne de l'image est toujours ramenée à la même valeur
        v = screen(s, 60, 80)
        return v * 110 / v.mean()
    d = camera(scene)
    assert len(d) == 30 and max(d) < 0.09


def test_ecran_absent():
    with pytest.raises(Unseen):
        camera(lambda s, t, r: np.full(SMALL[::-1], 90.0))


def test_un_mouvement_ne_passe_pas_pour_l_ecran():
    def scene(s, t, r):      # une main traverse l'image pendant l'apprentissage
        v = np.full(SMALL[::-1], 90.0)
        x = int(min(t, 1.9) * 60)
        v[20:70, x:x + 40] = 200
        return v
    with pytest.raises(Unseen):
        camera(scene)
