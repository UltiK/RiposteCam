import numpy as np
import pytest

from ripostecam.aim import AimHistory
from ripostecam.config import Config
from ripostecam.engine import Engine


def test_affichage_stable_a_l_arret_sans_retard_en_mouvement():
    rng, still, moving = np.random.default_rng(1), [], []
    a, b = AimHistory(), AimHistory()
    for k in range(200):
        t = k / 30
        a.add(t, rng.normal(0, 0.005, 2))
        b.add(t, (0.6 * t, 0.0))
        still.append(a.predict(t + 0.03, 0.025))
        moving.append(b.predict(t + 0.03, 0.025)[0] - 0.6 * (t + 0.055))
    jitter = np.std(np.array(still[30:]), axis=0).max()
    print(f"bruit 5 mm -> {1000 * jitter:.1f} mm, retard {1000 * np.abs(moving[30:]).max():.1f} mm à 0,6 m/s")
    assert jitter < 0.003 and np.abs(moving[30:]).max() < 0.01


@pytest.mark.parametrize("cals,allowed", [({}, True), ({"marqueurs": 0.02}, False), ({"marqueurs": 0.02, "photo": 0.77}, False),
                                          ({"marqueurs": 0.02, "photo": 0.03}, True)])
def test_la_photo_ne_secourt_que_si_elle_est_fiable(cals, allowed):
    d = lambda e: {"rvec": [0, 3.1, 0], "t": [0, -0.2, 0], "bore": [0, 0], "rms_m": e, "loo_m": e}
    eng = Engine(Config(mode="auto", calibrations={k: d(e) for k, e in cals.items()}), photo=False)
    assert eng._allowed("photo") is allowed and eng._allowed("marqueurs")
    eng.cfg.mode = "photo"
    assert eng._allowed("photo") and not eng._allowed("marqueurs")
