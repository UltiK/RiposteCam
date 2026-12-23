import numpy as np

from ripostecam.trigger import RATE, ClickDetector, ClickModel, pick_devices, pick_shots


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


def pulls(rng, n, gain=0.15):
    """Pressions complètes toutes les 1,4 s : armement, chute du chien 20 dB plus fort, retour de détente."""
    return [s for _ in range(n) for s in (click(rng, gain / 15), click(rng, gain), click(rng, gain / 15), *[np.zeros(1)] * 4)]


PULLS = lambda n: [100 + (7 * i + 1.5) * 0.2 for i in range(n)]
learned = lambda rng: ClickModel.learn(run(ClickDetector(), rng, pulls(rng, 8), gap=0.2))


def fired(rng, sounds, gap=0.2, model=None, context=lambda t: "tout"):
    times = []
    heard = run(ClickDetector(model or learned(rng), times.append, context), rng, sounds, gap)
    return times, heard


def test_apprentissage_puis_tri_des_bruits():
    rng = np.random.default_rng(3)
    sounds = [click(rng) if i % 2 == 0 else knock(rng) for i in range(60)]
    model = ClickModel.learn(run(ClickDetector(), rng, [click(rng) for _ in range(8)]))
    times, heard = fired(rng, sounds, 0.5, model)
    expected = [100 + (i + 0.5) * 0.5 for i in range(0, 60, 2)]
    print(f"{len(times)} tirs détectés sur 30, 30 leurres")
    assert len(times) == 30 and np.abs(np.array(times) - expected).max() < 0.005
    assert len([c for c in heard if c.verdict != "tir"]) == 30


def test_un_seul_tir_par_pression():
    rng = np.random.default_rng(5)
    heard = run(ClickDetector(), rng, pulls(rng, 8), gap=0.2)
    assert len(heard) == 24 and len(pick_shots(heard)) == 8
    times, _ = fired(rng, pulls(rng, 20))
    assert len(times) == 20 and np.abs(np.array(times) - PULLS(20)).max() < 0.005


def test_un_bruit_pendant_l_apprentissage_ne_durcit_pas_la_suite():
    """Une manipulation presque aussi forte que les tirs : avant, elle resserrait le seuil au point de perdre les tirs suivants."""
    rng = np.random.default_rng(11)
    sounds = pulls(rng, 8)
    sounds[3], sounds[17] = knock(rng), click(rng, 0.04)
    model = ClickModel.learn(run(ClickDetector(), rng, sounds, gap=0.2))
    times, _ = fired(rng, pulls(rng, 20, gain=0.06), model=model)      # tireur plus loin : 8 dB de moins
    assert len(times) == 20 and np.abs(np.array(times) - PULLS(20)).max() < 0.005


def test_armement_pris_pour_le_tir_ne_compte_pas_double():
    """Arme bien plus près du micro qu'à l'apprentissage : l'armement atteint le niveau d'un tir."""
    rng = np.random.default_rng(12)
    model = learned(rng)
    model.cocking = -200.0
    times, _ = fired(rng, pulls(rng, 20, gain=0.5), model=model)
    assert len(times) == 20 and np.all(np.min(np.abs(np.array(times)[:, None] - PULLS(20)), 1) < 0.21)


def test_tir_annonce_en_quelques_millisecondes():
    rng, now, late = np.random.default_rng(7), [0.0], []
    det = ClickDetector(learned(rng), lambda t: late.append((t, now[0] - t)))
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
    """Souffle, sifflements, grondement, et même un son au timbre exact du tir, mais qui dure."""
    rng = np.random.default_rng(9)
    model = ClickModel.learn(run(ClickDetector(), rng, [click(rng) for _ in range(8)], gap=0.6))
    n = np.arange(int(0.3 * RATE)) / RATE
    ramp = np.minimum(n / 0.1, 1)
    lasting = lambda: 0.02 * (sum(np.sin(2 * np.pi * f * n) for f in (3100, 5200, 8700)) + 0.5 * rng.normal(size=len(n)))
    sounds = [0.1 * rng.normal(size=len(n)) * ramp, 0.2 * np.sin(2 * np.pi * 2500 * n) * ramp, 0.2 * np.sin(2 * np.pi * 6000 * n), lasting(), lasting()]
    times, heard = fired(rng, sounds + [knock(rng) for _ in range(10)], 0.5, model)
    assert times == [] and "trop long" in {c.verdict for c in heard}


def test_contexte():
    """Arme hors de vue : seuls les tirs évidents. Haut-parleurs qui tonnent : rien."""
    rng = np.random.default_rng(13)
    model = learned(rng)
    exact = lambda gain: [burst(rng, (3100, 5200, 8700), 0.004, gain) for _ in range(10)]
    count = lambda gain, context: len(fired(rng, exact(gain), 0.8, model, lambda t: context)[0])
    assert count(0.15, "strict") == 10 and count(0.15, "rien") == 0
    assert count(0.04, "strict") == 0 and count(0.04, "net") == 0 and count(0.04, "tout") == 10      # 11,5 dB plus faible
    assert count(0.018, "tout") == 0 and count(0.018, "large") == 10                                 # 18,5 dB


def test_micro_integre_plutot_que_celui_du_casque_sans_fil():
    def d(name, i, o, rate=48000, delay=0.01):
        return {"name": name, "max_input_channels": i, "max_output_channels": o, "default_samplerate": rate, "default_low_output_latency": delay}
    pods = [d("AirPods Pro de X", 1, 0, 24000), d("AirPods Pro de X", 0, 2, 48000, 0.16), d("Micro MacBook Pro", 1, 0), d("Haut-parleurs MacBook Pro", 0, 2)]
    mic, out = pick_devices(pods, 0, 1)
    assert mic is pods[2] and out["wireless"] and out["ms"] == 160
    mic, out = pick_devices(pods, 2, 3)
    assert mic is pods[2] and not out["wireless"] and out["ms"] == 10
    assert pick_devices(pods[:1], 0, -1) == (pods[0], None)      # pas d'autre micro : celui-là vaut mieux que rien
    assert pick_devices(pods[1:3], -1, 0)[0] is pods[2]          # aucun micro par défaut dans le système
    usb = [d("Micro USB", 1, 0), d("Micro MacBook Pro", 1, 0)]
    assert pick_devices(usb, 0, -1)[0] is usb[0]                 # un micro filaire choisi dans le système est respecté
