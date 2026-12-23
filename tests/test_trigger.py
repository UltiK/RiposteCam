import numpy as np

from ripostecam.trigger import N_BANDS, RATE, ClickDetector, ClickModel, pick_devices, pick_shots, signature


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


def test_tir_annonce_en_quelques_millisecondes():
    rng, now, late = np.random.default_rng(7), [0.0], []
    model = ClickModel.from_events(run(ClickDetector(), rng, [click(rng) for _ in range(8)], gap=0.6))
    det = ClickDetector(model, lambda t: late.append((t, now[0] - t)))
    x = rng.normal(0, 0.001, 21 * RATE)
    for i in range(20):
        a = int((i + 0.5 + rng.uniform(0, 0.01)) * RATE)
        s = click(rng)
        x[a:a + len(s)] += s
    for i in range(0, len(x) - 127, 128):
        now[0] = (i + 128) / RATE
        det.feed(x[i:i + 128], i / RATE)
    print(f"annonce : médiane {1000 * np.median([d for _, d in late]):.1f} ms, maximum {1000 * max(d for _, d in late):.1f}")
    assert len(late) == 20 and max(d for _, d in late) < 0.009


def test_bruits_aussi_forts_que_le_tir():
    """Souffle, sifflement, grondement, même claquement noyé dans un bruit continu : rien de tout cela n'est un tir."""
    rng, shots = np.random.default_rng(9), []
    model = ClickModel.from_events(run(ClickDetector(), rng, [click(rng) for _ in range(8)], gap=0.6))
    n = np.arange(int(0.3 * RATE)) / RATE
    ramp = np.minimum(n / 0.1, 1)
    sounds = [0.1 * rng.normal(size=len(n)) * ramp, 0.2 * np.sin(2 * np.pi * 2500 * n) * ramp, 0.2 * np.sin(2 * np.pi * 6000 * n)]
    run(ClickDetector(model, shots.append), rng, sounds + [knock(rng) for _ in range(10)])
    assert shots == []


def test_ancien_reglage_converti():
    """Les réglages d'avant décrivaient 3 tranches de 10 ms : le choc est dans la plus forte."""
    rng = np.random.default_rng(3)
    hit = signature(click(rng)[:288])
    old = np.concatenate([rng.normal(0, .02, N_BANDS) - .1, hit + .2, rng.normal(0, .02, N_BANDS) - .1])
    m = ClickModel(old.tolist(), 0.43, 12.0, -20.0)
    assert len(m.template) == N_BANDS and m.score(hit) > 0.99 and m.min_similarity > 0.7 and m.min_level == -20.0


def test_micro_integre_plutot_que_celui_du_casque_sans_fil():
    def d(name, i, o, rate=48000, delay=0.01):
        return {"name": name, "max_input_channels": i, "max_output_channels": o, "default_samplerate": rate, "default_low_output_latency": delay}
    pods = [d("AirPods Pro de X", 1, 0, 24000), d("AirPods Pro de X", 0, 2, 48000, 0.16), d("Micro MacBook Pro", 1, 0), d("Haut-parleurs MacBook Pro", 0, 2)]
    mic, out = pick_devices(pods, 0, 1)
    assert mic is pods[2] and out["wireless"] and out["ms"] == 160
    mic, out = pick_devices(pods, 2, 3)
    assert mic is pods[2] and not out["wireless"] and out["ms"] == 10
    assert pick_devices(pods[:1], 0, -1) == (pods[0], None)      # pas d'autre micro : celui-là vaut mieux que rien
    usb = [d("Micro USB", 1, 0), d("Micro MacBook Pro", 1, 0)]
    assert pick_devices(usb, 0, -1)[0] is usb[0]                 # un micro filaire choisi dans le système est respecté
