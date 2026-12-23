import numpy as np

from ripostecam.trigger import RATE, ClickDetector, ClickModel, pick_shots


def burst(rng, freqs, decay, gain):
    t = np.arange(int(0.06 * RATE)) / RATE
    return gain * np.exp(-t / decay) * (sum(np.sin(2 * np.pi * f * t + rng.uniform(0, 6)) for f in freqs)
                                        + 0.5 * rng.normal(size=len(t)))


click = lambda r, g=0.1: burst(r, (3100, 5200, 8700), 0.004, g * r.uniform(0.6, 1.4))
knock = lambda r: burst(r, (1600, 1900), 0.02, 0.1)


def run(det, rng, sounds, gap=0.5):
    x = rng.normal(0, 0.001, int((len(sounds) + 1) * gap * RATE))
    for i, s in enumerate(sounds):
        a = int((i + 0.5) * gap * RATE)
        x[a:a + len(s)] += s
    out = []
    for i in range(0, len(x) - 127, 128):
        out += det.feed(x[i:i + 128], 100 + i / RATE)
    return out


def test_apprentissage_puis_tri_des_bruits():
    rng = np.random.default_rng(3)
    learned = [e[2] for e in run(ClickDetector(), rng, [click(rng) for _ in range(10)])]
    assert len(learned) == 10
    det = ClickDetector(ClickModel.learn(learned))
    sounds = [click(rng) if i % 2 == 0 else knock(rng) for i in range(60)]
    times = [e[0] for e in run(det, rng, sounds) if e[4]]
    expected = [100 + (i + 0.5) * 0.5 for i in range(0, 60, 2)]
    print(f"{len(times)} tirs détectés sur 30, 30 leurres")
    assert len(times) == 30
    assert np.abs(np.array(times) - expected).max() < 0.005


def test_un_seul_tir_par_pression():
    """Armement, chute du chien, retour de détente : même timbre, seul le deuxième (+20 dB) compte."""
    rng = np.random.default_rng(5)
    pulls = lambda n: [s for _ in range(n) for s in (click(rng, 0.01), click(rng, 0.15), click(rng, 0.01), np.zeros(1),
                                                    np.zeros(1), np.zeros(1), np.zeros(1))]
    heard = run(ClickDetector(), rng, pulls(8), gap=0.2)
    assert len(heard) == 24 and len(pick_shots(heard)) == 8
    times = [e[0] for e in run(ClickDetector(ClickModel.from_events(heard)), rng, pulls(20), gap=0.2) if e[4]]
    expected = [100 + (7 * i + 1.5) * 0.2 for i in range(20)]
    assert len(times) == 20 and np.abs(np.array(times) - expected).max() < 0.005
