"""Prépare les ambiances : une boucle et des sons ponctuels par lieu, les sons d'événements et la musique de la boîte de nuit.

Usage : python tools/assets/ambiances.py <dossier des sources> <freefirearmssfxlibrary> [nom du son...]
Le dossier contient les enregistrements CC0 cités dans game/assets/CREDITS.md : ceux de freesound.org nommés <numéro>.ogg (écoute
en haute qualité de leur page), et le morceau d'OpenGameArt sous son nom d'origine, 256x_oversampling_lossless.flac.
Demande ffmpeg (libvorbis), numpy et scipy. Le résultat est versionné : à relancer seulement pour changer les sons.
"""
import sys
from pathlib import Path

import numpy as np
from scipy.ndimage import maximum_filter1d, uniform_filter1d
from scipy.signal import butter, fftconvolve, sosfilt, sosfiltfilt

from sons import OUT, PLACES, RATE, load, response, save

LOOP = 72                  # s
LOOP_LEVEL = -26.0         # sonie des boucles (LUFS) : douce, une vingtaine de dB sous la crête d'un tir

# Boucles : (source, début, fin, niveau en dB, coupe-bas, coupe-haut).
LOOPS = {
    "sous_sol": [("451924", 0, 68, 0, 45, 5000), ("489401", 36, 109, -3, 45, 9000), ("454170", .5, 32, -7, 150, 8000)],
    "parking": [("144043", 2, 53, 0, 45, 7000), ("685772", 0, 59, -7, 45, 2500), ("119910", .5, 31, -12, 150, 3500)],
    "ruelle": [("745894", 156, 236, 0, 55, 6000), ("649075", 48, 128, -4, 60, 7000), ("352721", 2, 84, -9, 60, 3000)],
    "gare": [("741433", 114, 194, 0, 50, 9000), ("337106", 24, 104, -6, 90, 7000)],
    "boite": [("741283", .5, 70, 0, 90, 8000), ("871591", 4, 82, -4, 45, 7000), ("457606", 146, 226, -8, 120, 7000)],
    "stand": [("353159", 2, 82, 0, 45, 6000), ("724534", 1, 33, -4, 120, 7000)],
    "hall": [("353159", 2, 82, 0, 45, 3000), ("337106", 24, 104, -4, 90, 1400)],
}
# Sons ponctuels : (source, début, fin, montée, descente, coupe-bas, coupe-haut, part d'écho, lieu de l'écho).
SPOTS = {
    "goutte_1": ("860797", 3.64, 5.4, .004, .5, 250, 9000, .5, "sous_sol"),
    "goutte_2": ("696438", 5.84, 7.9, .004, .8, 250, 9000, .2, "sous_sol"),
    "tuyau": ("269692", 6.56, 7.9, .004, .5, 120, 5000, .9, "sous_sol"),
    "porte_loin": ("406197", .27, 2.6, .01, .8, 60, 1800, .9, "parking"),
    "portiere": ("832395", .06, 2.0, .004, .6, 70, 5000, .4, "parking"),
    "pneus": ("737192", 0, 1.28, .15, .4, 200, 5000, .8, "parking"),
    "demarrage": ("437352", .9, 6.3, .05, 2.2, 60, 4500, .5, "parking"),
    "chien_1": ("54545", .85, 4.6, .02, .8, 250, 5000, .3, "ruelle"),
    "chien_2": ("820267", 5.2, 8.9, .02, .8, 250, 5000, .2, "ruelle"),
    "sirene": ("139324", .5, 5.4, 1.2, 1.8, 250, 1800, .8, "ruelle"),
    "scooter": ("450698", 6.6, 12.6, 2.0, 2.5, 70, 3500, .3, "ruelle"),
    "fenetre": ("455758", 5.93, 7.7, .01, .8, 90, 3500, .5, "ruelle"),
    "valise": ("423705", .4, 4.3, .8, 1.4, 90, 5000, .5, "gare"),
    "train": ("250516", 2.6, 9.4, 2.0, 2.8, 45, 5000, .4, "gare"),
    "klaxon_train": ("20065", 0, 2.6, .03, .8, 200, 5000, .8, "gare"),
    "rires_1": ("324894", .5, 2.7, .08, .4, 180, 6000, .4, "ruelle"),
    "rires_2": ("242238", .3, 5.0, .3, 1.5, 180, 5000, .4, "ruelle"),
    "klaxon": ("434878", 0, .87, .01, .1, 200, 3500, .6, "ruelle"),
    "bouteille": ("416288", 0, .74, .004, .1, 400, 7000, .5, "ruelle"),
    "tirs_voisins": ("402791", 40.35, 47.4, .01, .8, 45, 420, .5, "stand"),
}
SPOT_LEVEL = -20.0         # sonie du passage le plus fort (0,4 s)

# Événements : (source, début, fin, montée, descente, coupe-bas, coupe-haut), francs dès le début, sans écho : le jeu l'ajoute.
EVENTS = {
    "porte_claque_1": ("571797", .985, 2.3, .002, .5, 45, 12000),
    "porte_claque_2": ("440261", .13, 1.35, .002, .4, 45, 12000),
    "verre_brise_1": ("221528", .315, 1.5, .002, .4, 150, 12000),
    "verre_brise_2": ("141563", .185, 1.68, .002, .3, 100, 11000),
    "alarme_voiture": ("150981", .05, 7.2, .005, .6, 250, 9000),
    "cri_femme_1": ("609973", .17, 1.6, .01, .3, 200, 10000),
    "cri_femme_2": ("169811", .31, 1.75, .01, .15, 200, 10000),
    "cri_homme_1": ("219719", .11, 1.45, .01, .3, 120, 9000),
    "cri_homme_2": ("221544", .36, 1.7, .01, .15, 120, 9000),
    "panique_1": ("491405", .3, 4.3, .02, 1.2, 150, 9000),
    "panique_2": ("491405", 24.6, 28.6, .02, 1.2, 150, 9000),
    "dispute": ("480803", 8.0, 14.5, .15, .8, 120, 6000),
    "course": ("257700", .02, 3.6, .002, .5, 60, 9000),
}
EVENT_PEAK = .8

BPM = 127.0
BEAT = 60 / BPM
MUSIC = ("256x_oversampling_lossless.flac", 60.6, 64)     # début du passage (s), nombre de mesures


def weighted(x):
    """Pondération K (BS.1770) : la sonie perçue plutôt que le niveau."""
    k = [[1.53512485958697, -2.69169618940638, 1.19839281085285, 1, -1.69065929318241, .73248077421585],
         [1, -2, 1, 1, -1.99004745483398, .99007225036621]]
    y = sosfilt(k, x, axis=0) ** 2
    return y.sum(1) if y.ndim > 1 else y


def loudness(x, window=None):
    """Sonie en LUFS : moyenne, ou passage le plus fort sur `window` secondes."""
    p = weighted(x)
    if window:
        n = min(int(window * RATE), len(p))
        c = np.cumsum(np.concatenate(([0], p)))
        return -.691 + 10 * np.log10(((c[n:] - c[:-n]) / n).max() + 1e-12)
    return -.691 + 10 * np.log10(p.mean() + 1e-12)


def filtered(x, lo, hi):
    y = sosfiltfilt(butter(2, lo, "high", fs=RATE, output="sos"), x, axis=0)
    return sosfiltfilt(butter(2, min(hi, 22000), "low", fs=RATE, output="sos"), y, axis=0)


def soften(x, slope=2.5):
    """Arrondit les attaques aiguës, que le micro prendrait pour l'arme : au-dessus de 1 kHz, le niveau monte de `slope` dB par ms au plus."""
    top = sosfiltfilt(butter(3, 1000, "high", fs=RATE, output="sos"), x, axis=0)
    e = top ** 2 if x.ndim == 1 else (top ** 2).sum(1)
    level = 10 * np.log10(np.maximum(maximum_filter1d(uniform_filter1d(e, 96), 144), 1e-7))
    ramp = np.arange(len(x)) * slope / 48
    g = 10 ** ((np.minimum.accumulate(level - ramp) + ramp - level) / 20)
    return x - top * (1 - (g if x.ndim == 1 else g[:, None]))


def stretch(x, n, fade=3.0):
    """Prolonge un enregistrement jusqu'à n échantillons, en fondant sa fin dans son début."""
    k = int(fade * RATE)
    up = np.sin(np.linspace(0, np.pi / 2, k))[:, None]
    y = x
    while len(y) < n:
        y = np.concatenate((y[:-k], y[-k:] * up[::-1] + x[:k] * up, x[k:]))
    return y[:n]


def close(x, n, fade):
    """Boucle de n échantillons : ce qui suit la fin se fond dans le début."""
    k = int(fade * RATE)
    up = np.sin(np.linspace(0, np.pi / 2, k))[:, None]
    y = x[:n].copy()
    y[:k] = y[:k] * up + x[n:n + k] * up[::-1]
    return y


def loop(src, layers):
    n, k = LOOP * RATE, 4 * RATE
    mix = np.zeros((n, 2))
    for name, a, b, db, lo, hi in layers:
        x = filtered(load(src / f"{name}.ogg")[int(a * RATE):int(b * RATE)], lo, hi)
        x = close(stretch(x, n + k), n, 4)
        mix += x * 10 ** ((db - loudness(x)) / 20)
    three = np.concatenate((mix[-RATE:], mix, mix[:RATE]))      # la retouche des attaques ne doit pas marquer la couture
    mix = soften(three)[RATE:-RATE]
    return mix * 10 ** ((LOOP_LEVEL - loudness(mix)) / 20)


def excerpt(src, name, a, b, up, down, lo, hi):
    """Extrait mono, aux bords adoucis."""
    x = load(src / f"{name}.ogg").mean(1)
    pad = int(.2 * RATE)
    x = filtered(np.pad(x, pad), lo, hi)[pad:-pad][int(a * RATE):int(b * RATE)]
    for k, w in ((int(up * RATE), slice(None)), (int(down * RATE), slice(None, None, -1))):
        x[w][:k] *= np.sin(np.linspace(0, np.pi / 2, k)) ** 2
    return x


def echo(x, wet, place, rng):
    """Éloigne un son : son écho dans le lieu, à la part voulue."""
    p = dict(PLACES[place], length=min(PLACES[place]["length"], 2.0))
    y = np.pad(x, (0, int(1.2 * RATE)))
    e = fftconvolve(y, response(p, rng).mean(1))[:len(y)]
    k = int(1.0 * RATE)
    e[-k:] *= np.cos(np.linspace(0, np.pi / 2, k)) ** 2
    return y * (1 - .5 * wet) + e * wet * np.sqrt((x ** 2).sum() / ((e ** 2).sum() + 1e-12))


def spot(src, cut, rng):
    *cut, wet, place = cut
    x = soften(echo(excerpt(src, *cut), wet, place, rng))
    return x * min(10 ** ((SPOT_LEVEL - loudness(x, .4)) / 20), .7 / np.abs(x).max())


def announce(src, rng):
    """Carillon à trois notes, puis une annonce noyée dans l'écho du hall : on entend une voix, pas les mots."""
    t = np.arange(int(1.1 * RATE)) / RATE
    y = np.zeros(int(6 * RATE))
    for i, f in enumerate((587.3, 740.0, 880.0)):
        a = int(.32 * i * RATE)
        y[a:a + len(t)] += np.sin(2 * np.pi * f * t) * np.exp(-t / .35) * np.minimum(t / .01, 1)
    v = excerpt(src, "395929", 34.0, 38.2, .1, .4, 350, 2000)
    y[int(1.35 * RATE):][:len(v)] += v * 1.2 / np.abs(v).max()
    return echo(y, .97, "gare", rng)[:int(6 * RATE)] * np.minimum(1, np.linspace(6, 0, 6 * RATE))


def far_shots(src, rng):
    """Des tirs ailleurs dans le bâtiment : il n'en reste que le grave et l'écho."""
    return echo(excerpt(src, "402791", 40.35, 44.6, .01, .8, 45, 500), .9, "gare", rng)


def bangers(src):
    """Trois pétards dans une rue de Paris, une nuit de 14 juillet."""
    x = filtered(load(src / "43444.ogg").mean(1), 120, 9000)
    y = np.zeros(int(2.2 * RATE))
    for at, t in ((0, 1.17), (.34, 5.42), (.95, 25.66)):
        a = int(t * RATE)
        a += int(np.argmax(np.abs(x[a:a + 9600]) > .3 * np.abs(x[a:a + 9600]).max())) - 48
        p = x[a:a + int(1.2 * RATE)] * np.exp(-np.maximum(np.arange(int(1.2 * RATE)) / RATE - .1, 0) / .22)
        i = int(at * RATE)
        y[i:i + len(p)] += (p / np.abs(p).max())[:len(y) - i]
    return y


def handling(library, *parts):
    """Manipulations du pistolet qui a servi aux détonations : (prise, début, fin, instant, niveau)."""
    y = np.zeros(int((max(at + b - a for _, a, b, at, _ in parts) + .05) * RATE))
    for take, a, b, at, gain in parts:
        x = filtered(load(library / f"Master Tracks/Walther PPQ/X_{take}.wav").mean(1), 90, 9000)[int(a * RATE):int(b * RATE)]
        k = int(.05 * RATE)
        x[:96] *= np.linspace(0, 1, 96)
        x[-k:] *= np.linspace(1, 0, k)
        i = int(at * RATE)
        y[i:i + len(x)] += gain * x / np.abs(x).max()
    return y


def cut_off(src):
    """Le disjoncteur claque, le ronflement des tubes s'éteint."""
    x = np.pad(excerpt(src, "131599", .27, 1.5, .002, .8, 45, 7000), (0, int(.2 * RATE)))
    t = np.arange(len(x)) / RATE
    hum = excerpt(src, "119910", 5, 5 + len(x) / RATE, .001, .01, 90, 6000)[:len(x)]
    hum = np.pad(hum, (0, len(x) - len(hum))) * np.exp(-np.maximum(t - .05, 0) / .12) * (1 + .5 * np.sin(2 * np.pi * 17 * t))
    return x / np.abs(x).max() + .22 * hum / np.abs(hum).max()


def back_on(src):
    """Le disjoncteur, puis les tubes qui claquettent avant de tenir."""
    x = np.pad(excerpt(src, "131599", .27, .75, .002, .3, 60, 5000), (0, int(2.2 * RATE)))
    tubes = excerpt(src, "145115", 1.18, 3.0, .005, .5, 150, 9000)
    a = int(.3 * RATE)
    x = .7 * x / np.abs(x).max()
    x[a:a + len(tubes)] += tubes / np.abs(tubes).max()
    t = np.arange(len(x)) / RATE
    hum = excerpt(src, "119910", 5, 5 + len(x) / RATE, .001, .6, 90, 6000)[:len(x)]
    return x + .12 * np.pad(hum, (0, len(x) - len(hum))) / np.abs(hum).max() * np.clip((t - .5) / .4, 0, 1)


def thump(src):
    """Choc sourd dans le corps : le grave d'un coup, presque sans aigu."""
    x = np.pad(excerpt(src, "685204", .055, .5, .001, .25, 40, 700), (0, int(.1 * RATE)))
    t = np.arange(len(x)) / RATE
    body = np.sin(2 * np.pi * (58 * t + 1.1 * (1 - np.exp(-t / .02)))) * np.exp(-t / .09) * np.minimum(t / .002, 1)
    return x / np.abs(x).max() + 1.1 * body


def music(src):
    name, a, bars = MUSIC
    n, i = round(bars * 4 * BEAT * RATE), round(a * RATE)
    return close(load(src / name)[i:i + n + RATE], n, .02)


def main(src, library, only):
    rng = np.random.default_rng(1)
    made = {}
    for place, layers in LOOPS.items():
        made[f"ambiance_{place}"] = lambda layers=layers: loop(src, layers)
    for name, cut in SPOTS.items():
        made[f"ponctuel_{name}"] = lambda cut=cut: spot(src, cut, rng)
    made["ponctuel_annonce"] = lambda: spot_level(announce(src, rng))
    for name, cut in EVENTS.items():
        made[name] = lambda cut=cut: excerpt(src, *cut)
    made["tirs_loin"] = lambda: far_shots(src, rng)
    made["petard"] = lambda: bangers(src)
    made["recharge"] = lambda: handling(library, (3, .78, 1.13, 0, .5), (2, .69, .9, .62, .8), (17, 1.12, 1.4, 1.08, 1))
    made["vide"] = lambda: handling(library, (18, .55, .72, 0, 1))
    made["coupure"] = lambda: cut_off(src)
    made["rallumage"] = lambda: back_on(src)
    made["touche"] = lambda: thump(src)
    made["musique_boite"] = lambda: music(src)
    for name, make in made.items():
        if only and name not in only:
            continue
        x = make()
        if not name.startswith(("ambiance_", "ponctuel_")):
            x = soften(x)
            x = x * EVENT_PEAK / np.abs(x).max()
        save(x, OUT / f"{name}.ogg", 4 if name.startswith("musique") else 2 if name.startswith("ambiance_") else 3)
        print(f"{name:24s} {len(x) / RATE:6.2f} s  sonie {loudness(x):6.1f}  passage fort {loudness(x, min(.4, len(x) / RATE)):6.1f}  "
              f"crête {20 * np.log10(np.abs(x).max()):5.1f} dB  {(OUT / f'{name}.ogg').stat().st_size / 1024:6.0f} Ko", flush=True)


def spot_level(x):
    x = soften(x)
    return x * min(10 ** ((SPOT_LEVEL - loudness(x, .4)) / 20), .7 / np.abs(x).max())


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3:])
