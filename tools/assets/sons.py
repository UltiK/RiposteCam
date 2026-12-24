"""Prépare les sons du stand : détonation, culasse, douille, écho de chaque lieu, bip du chronomètre.

Usage : python tools/assets/sons.py <freefirearmssfxlibrary> <dossier des douilles> [lieu à refaire, ou « fusils »...]
Le dossier des douilles contient deux enregistrements CC0 de freesound.org, renommés 318964.ogg et 834236.ogg.
Demande ffmpeg (libvorbis), numpy et scipy. Le résultat est versionné : à relancer seulement pour changer les sons.
"""
import subprocess
import sys
import wave
from pathlib import Path

import numpy as np
from scipy.signal import butter, correlate, fftconvolve, sosfilt, sosfiltfilt

OUT = Path(__file__).resolve().parents[2] / "game" / "assets" / "sons"
RATE = 48000
# Prises du Walther PPQ 9 mm captées en même temps par deux micros : (prise A, prise B, instants dans A, dans B).
TAKES = [(31, 30, (1.08, 5.24), (1.38, 5.54)), (33, 32, (0.93, 5.37), (1.05, 5.49)), (35, 34, (1.33, 6.98), (1.08, 6.73))]
# Fermeture de la culasse du même pistolet, enregistrée seule : (prise, instant du choc).
SLIDES = [(15, 0.680), (16, 0.921), (9, 3.008), (21, 0.821), (22, 1.788), (21, 2.750)]
# Armes longues des agresseurs, mêmes sources : (prise, instants des départs), puis (prise, début, durée) de deux coups de pompe.
LONG = {"pompe": [("Mossberg/N_30P", (1.69, 4.96)), ("Mossberg/N_26P", (.78,))], "assaut": [("AK-47/C_34P", (.83, 9.11, 13.56, 17.94))]}
RACKS = [("N_21", .30, .42), ("N_21", 1.11, .42)]
SLIDE_AT = 0.040           # s après le départ : écart mesuré sur les tirs de la même arme avec silencieux
SLIDE_LEVEL = 0.055        # entre 2 et 9 kHz, pour un coup dont la crête vaut 1 : net, mais 12 dB sous le souffle
# Douilles de 9 mm sur carrelage, puis étuis sur béton : (fichier, instant, durée).
CASES = [("318964", 0.09, 1.02), ("318964", 19.01, .74), ("318964", 39.29, 1.1), ("834236", 11.96, 1.15), ("834236", 8.19, 1.0)]

# Écho : durée de la traîne (s) dans le grave, le médium et l'aigu, montée (s), premières réflexions (ms, force), niveau.
PLACES = {
    "sous_sol": dict(rt=(1.55, 1.25, .69), rise=.03, first=((13, 9), (19, -8), (27, 7), (38, -6), (52, 5)), wet=1.05, length=1.9),
    "parking": dict(rt=(2.4, 1.9, .9), rise=.05, first=((9, 8), (16, -7), (31, 7), (47, -6), (71, 5), (96, 4)), wet=1.25, length=2.8),
    "ruelle": dict(rt=(.95, .75, .4), rise=.02, first=((11, 10), (23, -9), (36, 7), (58, 6), (141, 7), (233, -4)), wet=.75, length=1.6),
    "gare": dict(rt=(3.6, 2.9, 1.2), rise=.16, first=((14, 7), (62, 4), (118, 5), (171, -5), (246, 4)), wet=.95, length=3.6),
    "boite": dict(rt=(1.2, .95, .5), rise=.03, first=((17, 9), (39, -8), (64, 7), (97, 6), (188, 6), (305, -4)), wet=.65, length=1.8),
    "stand": dict(rt=(1.1, .8, .42), rise=.02, first=((9, 9), (12, -8), (26, 7), (31, -6), (53, 5), (163, 5)), wet=.9, length=1.5),
}
BEEP = 2400.0, .30         # Hz, s : buzzer d'un chronomètre de tir


def load(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-ar", str(RATE), "-ac", "2", "-f", "f32le", "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, "<f4").reshape(-1, 2).astype(float)


def cut(x, t, length=2.2, pre=0.02):
    """Extrait calé sur le vrai début du coup, à l'échantillon près."""
    a = int((t - 0.15) * RATE)
    env = np.abs(x[a:a + int(0.3 * RATE)]).max(1)
    on = a + int(np.argmax(env > 0.25 * env.max()))
    return x[on - int(pre * RATE):on + int(length * RATE)].copy()


def align(a, b):
    n = min(len(a), len(b))
    c = correlate(b[:4000, 0], a[:4000, 0], mode="full")
    lag = int(np.argmax(np.abs(c))) - 3999
    b = np.roll(b, -lag, axis=0)
    return a[:n], b[:n] * np.sign(c[lag + 3999])


def band(x, lo, hi, order=2):
    return sosfiltfilt(butter(order, (lo, hi), "band", fs=RATE, output="sos"), x, axis=0)


def rms(x):
    return np.sqrt((x ** 2).mean())


def dry(x, hold=.07, fade=.055):
    """Le coup sans l'écho du lieu d'enregistrement : la traîne d'origine s'éteint en un quart de seconde."""
    t = np.arange(int(.45 * RATE)) / RATE
    y = x[:len(t)] * np.exp(-np.maximum(t - hold, 0) / fade)[:, None]
    y[:24] *= np.linspace(0, 1, 24)[:, None]
    return y


def squash(x, drive):
    """Compression douce de l'attaque, pour garder l'ampleur sans écrêter."""
    return np.tanh(drive * x / np.abs(x).max()) / np.tanh(drive)


def blast(x, push):
    """Le coup tel qu'un micro proche le subit : le souffle reste au plafond une soixantaine de millisecondes, l'attaque claque, la poitrine
    encaisse. push : force du tassement."""
    t = np.arange(len(x)) / RATE
    env = np.sqrt(np.convolve((x ** 2).mean(1), np.hanning(480) / 240, "same")) + 1e-4
    y = x * np.minimum((env / env.max()) ** -push, 14)[:, None]                    # tassement : remonte le corps du coup sous son attaque
    thump = np.sin(2 * np.pi * (52 * t + 95 * .035 * (1 - np.exp(-t / .035)))) * np.minimum(t / .002, 1) * np.exp(-t / .060)
    y = y / np.abs(y).max() + (.20 * thump)[:, None] + .20 * band(y, 110, 420) / np.abs(y).max()
    crack = np.exp(-t / .006)[:, None] * sosfiltfilt(butter(2, 2500, "high", fs=RATE, output="sos"), x, axis=0)
    y += .6 * crack / np.abs(crack).max()
    y -= .5 * band(y, 38, 130, 1)                                                   # le grave seul mangerait la place du claquement
    return squash(sosfilt(butter(2, 38, "high", fs=RATE, output="sos"), y, axis=0), 5)


def hush(x, after, gain):
    """Baisse l'aigu de la traîne, sans toucher au corps du coup : sur haut-parleurs, c'est là que le micro guette le tir suivant."""
    t = np.arange(len(x)) / RATE
    return x - ((1 - gain) * np.clip((t - after) / .03, 0, 1))[:, None] * sosfiltfilt(butter(2, 1300, "high", fs=RATE, output="sos"), x, axis=0)


def slide(src, take, t):
    """Choc de fermeture de la culasse, son tintement remonté : c'est lui qui fait « métal »."""
    x = load(src / f"X_{take}.wav")
    a = int((t - .025) * RATE)
    s = sosfiltfilt(butter(3, 900, "high", fs=RATE, output="sos"), x[a:a + int(.3 * RATE)], axis=0)
    env = np.sqrt(np.convolve((s ** 2).mean(1), np.hanning(240) / 120, "same")) + 1e-6
    s = s * (env / env.max())[:, None] ** -.38
    on = int(np.argmax(np.abs(s).max(1) > .5 * np.abs(s).max()))
    s = s[max(0, on - int(.022 * RATE)):]           # garde le décrochage de l'arrêtoir, juste avant
    n = len(s)
    return s * np.clip((n - np.arange(n)) / (.08 * RATE), 0, 1)[:, None], min(on, int(.022 * RATE))


def with_slide(shot, clack, on):
    """La culasse se referme 40 ms après le départ. Le souffle s'efface un peu à cet instant, comme au casque antibruit."""
    y = shot.copy()
    t = np.arange(len(y)) / RATE
    y -= band(y, 1800, 11000) * (.45 * np.clip((t - .030) / .008, 0, 1) * np.clip((.13 - t) / .05, 0, 1))[:, None]
    a = int(SLIDE_AT * RATE)
    w = slice(a, a + int(.018 * RATE))
    c = np.zeros_like(y)
    m = min(len(clack), len(y) - (a - on))
    c[a - on:a - on + m] = clack[:m]
    c *= max(SLIDE_LEVEL * np.abs(shot).max(), 1.6 * rms(band(y, 2000, 9000)[w])) / rms(band(c, 2000, 9000)[w])
    return y + c


def response(p, rng):
    """Réponse du lieu : premières réflexions nettes, puis traîne diffuse plus courte dans l'aigu."""
    n = int(p["length"] * RATE)
    t = np.arange(n) / RATE
    ir = np.zeros((n, 2))
    for (lo, hi, g), rt in zip(((120, 700, 1.0), (700, 3000, .9), (3000, 9000, .45)), p["rt"]):
        x = sosfilt(butter(2, (lo, hi), "band", fs=RATE, output="sos"), rng.normal(size=(n, 2)), axis=0)
        ir += x / x.std() * g * np.exp(-6.9 * t / rt)[:, None]
    ir *= np.clip((t - .010) / p["rise"], 0, 1)[:, None]
    for ms, g in p["first"]:
        for ch in (0, 1):
            ir[int((ms + 1.7 * ch) * RATE / 1000), ch] += g
    return ir


def tail(x, p, rng):
    """L'écho seul du son x, au niveau voulu par rapport au direct, éteint sans cassure."""
    n = int(p["length"] * RATE)
    y = fftconvolve(np.pad(x, ((0, max(0, n - len(x))), (0, 0)))[:n], response(p, rng), axes=0)[:n]
    k = int(.4 * n)
    y[-k:] *= np.cos(np.linspace(0, np.pi / 2, k))[:, None] ** 2
    ref = slice(0, int(.25 * RATE))
    return p["wet"] * y * rms(x[ref]) / rms(y[ref])


def case(folder, name, t, length):
    """Une douille qui rebondit, à droite et un peu derrière : l'éjection se fait de ce côté."""
    x = load(folder / f"{name}.ogg").mean(1)[int((t - .004) * RATE):][:int(length * RATE)]
    x = sosfiltfilt(butter(4, 1500 if name == "834236" else 500, "high", fs=RATE, output="sos"), x)
    k = int(.12 * RATE)
    x[-k:] *= np.linspace(1, 0, k)
    x[:96] *= np.linspace(0, 1, 96)
    late = np.concatenate((np.zeros(19), x[:-19]))       # 0,4 ms de retard à l'oreille gauche
    return np.stack((.38 * late, x), 1) / np.abs(x).max()


def beep():
    """Le chronomètre, tenu par l'instructeur derrière l'épaule droite du tireur : buzzer piézo presque pur, et l'écho du stand."""
    pitch, length = BEEP
    t = np.arange(int(length * RATE)) / RATE
    turn = 2 * np.pi * pitch * (t - .0004 * np.exp(-t / .006))      # il met quelques millisecondes à s'installer
    x = np.sin(turn) + .14 * np.sin(2 * turn + .6) + .28 * np.sin(3 * turn + 1.1) + .07 * np.sin(5 * turn)
    x = np.pad(x * np.minimum(t / .002, 1) * np.clip((length - t) / .006, 0, 1), (0, int(.9 * RATE)))
    y = np.stack((.74 * np.roll(x, 14), x), 1)
    return y + tail(y, dict(PLACES["stand"], length=len(x) / RATE, wet=.28), np.random.default_rng(7))


def save(x, path, quality=5):
    path.parent.mkdir(parents=True, exist_ok=True)
    data = (np.clip(x, -1, 1) * 32767).astype("<i2").tobytes()
    if path.suffix == ".ogg":
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "s16le", "-ar", str(RATE), "-ac", str(x.ndim), "-i", "-", "-c:a", "libvorbis",
                        "-q:a", str(quality), "-map_metadata", "-1", str(path)], input=data, check=True)
        return
    with wave.open(str(path), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data)


def long_guns(library):
    """Coups d'un fusil à pompe et d'un fusil d'assaut, entendus à quelques mètres, et la pompe qu'on actionne."""
    distant = {"pompe": 4200, "assaut": 6500}
    for kind, takes in LONG.items():
        shots = [cut(load(library / "Prepared SFX" / f"{take}.wav"), t) for take, at in takes for t in at]
        for n, x in enumerate(shots):
            y = blast(sosfilt(butter(2, distant[kind], "low", fs=RATE, output="sos"), x / np.abs(x).max(), axis=0)[int(.019 * RATE):], .4)
            y = hush(dry(y, .12, .09) if kind == "pompe" else dry(y, .07, .055), .10, .3)
            save(.75 * y / np.abs(y).max(), OUT / f"tir_{kind}_{n + 1}.wav")
    for n, (take, t, lasts) in enumerate(RACKS):
        x = band(load(library / "Master Tracks/Mossberg" / f"{take}.wav"), 180, 9000)[int(t * RATE):int((t + lasts) * RATE)]
        k = int(.05 * RATE)
        x[:k // 5] *= np.linspace(0, 1, k // 5)[:, None]
        x[-k:] *= np.linspace(1, 0, k)[:, None]
        save(.7 * x / np.abs(x).max(), OUT / f"pompe_{n + 1}.ogg")


def main(library, cases, only):
    if not only or "fusils" in only:
        long_guns(library)
    if only == ["fusils"]:
        return
    src = library / "Master Tracks/Walther PPQ"
    low = butter(2, 140, "low", fs=RATE, output="sos")
    distant = butter(2, 5200, "low", fs=RATE, output="sos")
    pairs = []
    for ia, ib, ta, tb in TAKES:
        a, b = (load(src / f"X_{i}.wav") for i in (ia, ib))
        pairs += [align(cut(a, x), cut(b, y)) for x, y in zip(ta, tb)]
    shots = []
    for n, (p, q) in enumerate(pairs):
        p, q = p / np.abs(p).max(), q / np.abs(q).max()
        near = blast((p + .7 * q + .8 * sosfilt(low, p, axis=0))[int(.019 * RATE):], .5)
        shots.append(hush(dry(near, .10, .075), .10, .3))
        if only:
            continue
        mine = with_slide(shots[-1], *slide(src, *SLIDES[n]))
        save(.95 * mine / np.abs(mine).max(), OUT / f"tir_{n + 1}.wav")
        far = dry(blast(sosfilt(distant, q, axis=0)[int(.019 * RATE):], .3), .08, .06)
        save(.70 * far / np.abs(far).max(), OUT / f"tir_adverse_{n + 1}.wav")
    y = beep()
    save(.5 * y / np.abs(y).max(), OUT / "bip.ogg")
    drops = [case(cases, *c) for c in CASES]
    for i, (place, p) in enumerate(PLACES.items()):
        if only and place not in only:
            continue
        for k in (0, 1):
            save(hush(.86 * tail(shots[2 * k], p, np.random.default_rng(10 * i + k)), .02, .3), OUT / f"echo_{place}_{k + 1}.ogg")
        for k, x in enumerate(drops):
            n = int(1.7 * RATE)
            q = dict(p, length=1.7, wet=.25 * p["wet"], rt=[min(r, 1.6) for r in p["rt"]])
            y = np.pad(x, ((0, n - len(x)), (0, 0))) + tail(x, q, np.random.default_rng(100 + 10 * i + k))
            save(.5 * y / np.abs(y).max(), OUT / f"douille_{place}_{k + 1}.ogg")


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3:])
