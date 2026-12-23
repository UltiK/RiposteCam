"""Prépare les personnages et les sons du stand à partir des sources libres, déjà clonées.

Usage : python tools/assets/build_assets.py <microsoft-rocketbox> <freefirearmssfxlibrary>
Puis   : godot --headless --path game --import
         godot --headless --path game --script ../tools/assets/bake_animations.gd -- <microsoft-rocketbox>
Demande ffmpeg, numpy, scipy et pillow. Le résultat est versionné : à relancer seulement pour changer les ressources.
"""
import subprocess
import sys
import wave
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.signal import butter, correlate, fftconvolve, sosfilt

OUT = Path(__file__).resolve().parents[2] / "game" / "assets"
PEOPLE = ["Male_Adult_01", "Male_Adult_05", "Male_Adult_08", "Male_Adult_14", "Male_Adult_18",
          "Female_Adult_01", "Female_Adult_05", "Female_Adult_11"]
RATE = 48000
# Prises du Walther PPQ 9 mm captées en même temps par deux micros : (prise A, prise B, instants dans A, dans B).
TAKES = [(31, 30, (1.08, 5.24), (1.38, 5.54)), (33, 32, (0.93, 5.37), (1.05, 5.49)), (35, 34, (1.33, 6.98), (1.08, 6.73))]


def people(src):
    for name in PEOPLE:
        dst = OUT / "personnages" / name.lower()
        dst.mkdir(parents=True, exist_ok=True)
        folder = src / "Assets/Avatars/Adults" / name
        for tga in sorted((folder / "Textures").glob("*.tga")):
            kind = tga.stem.split("_", 1)[1]            # body_color, head_normal, opacity_color...
            if "wrinkle" in kind or kind.endswith("specular"):
                continue
            img = Image.open(tga)
            if kind.startswith("opacity"):
                img.resize((512, 512), Image.LANCZOS).save(dst / f"{kind}.png", optimize=True)
            else:
                img.convert("RGB").resize((1024, 1024), Image.LANCZOS).save(dst / f"{kind}.jpg", quality=88)


def load(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(path), "-ar", str(RATE), "-ac", "2", "-f", "f32le", "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, "<f4").reshape(-1, 2).astype(float)


def cut(x, t, length=2.2, pre=0.02):
    """Extrait calé sur le vrai début du coup, à l'échantillon près."""
    a = int((t - 0.15) * RATE)
    env = np.abs(x[a:a + int(0.3 * RATE)]).max(1)
    on = a + int(np.argmax(env > 0.25 * env.max()))
    seg = x[on - int(pre * RATE):on + int(length * RATE)].copy()
    return seg


def align(a, b):
    n = min(len(a), len(b))
    c = correlate(b[:4000, 0], a[:4000, 0], mode="full")
    lag = int(np.argmax(np.abs(c))) - 3999
    b = np.roll(b, -lag, axis=0)
    return a[:n], b[:n] * np.sign(c[lag + 3999])


def hall(x, wet, rng, rt60=1.25):
    """Écho d'un grand volume en béton : premières réflexions nettes, puis traîne diffuse plus courte dans l'aigu."""
    n = int(1.6 * RATE)
    t = np.arange(n) / RATE
    ir = np.zeros((n, 2))
    for lo, hi, rt in ((120, 700, 1.25), (700, 3000, 1.0), (3000, 9000, 0.55)):
        band = sosfilt(butter(2, (lo, hi), "band", fs=RATE, output="sos"), rng.normal(size=(n, 2)), axis=0)
        ir += band / band.std() * np.exp(-6.9 * t / (rt * rt60))[:, None] * {120: 1.0, 700: 0.9, 3000: 0.45}[lo]
    ir *= np.clip((t - 0.012) / 0.03, 0, 1)[:, None]
    for ms, g in ((13, 9), (19, -8), (27, 7), (38, -6), (52, 5)):
        for ch in (0, 1):
            ir[int((ms + 1.7 * ch) * RATE / 1000), ch] += g
    y = fftconvolve(x, ir, axes=0)[:len(x)]
    ref = lambda v: np.sqrt((v[: int(0.25 * RATE)] ** 2).mean())
    return x + wet * y * ref(x) / ref(y)


def finish(x, drive, pre):
    """Compression douce de l'attaque, pour garder l'ampleur sans écrêter, puis fondu."""
    x = x / np.abs(x).max()
    x = np.tanh(drive * x) / np.tanh(drive)
    fade = np.ones(len(x))
    k = int(0.5 * RATE)
    fade[-k:] = np.cos(np.linspace(0, np.pi / 2, k)) ** 2
    fade[:pre] = np.linspace(0, 1, pre)
    return 0.97 * x * fade[:, None] / np.abs(x).max()


def save(x, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes((np.clip(x, -1, 1) * 32767).astype("<i2").tobytes())


def sounds(src):
    low = butter(2, 140, "low", fs=RATE, output="sos")
    distant = butter(2, 5200, "low", fs=RATE, output="sos")
    n = 0
    for ia, ib, ta, tb in TAKES:
        a, b = (load(src / "Master Tracks/Walther PPQ" / f"X_{i}.wav") for i in (ia, ib))
        for x, y in zip(ta, tb):
            n += 1
            p, q = align(cut(a, x), cut(b, y))
            p, q = p / np.abs(p).max(), q / np.abs(q).max()
            rng = np.random.default_rng(n)
            near = p + 0.7 * q + 0.8 * sosfilt(low, p, axis=0)
            save(finish(hall(near[int(0.019 * RATE):], 0.55, rng), 3.5, 24), OUT / "sons" / f"tir_{n}.wav")
            far = sosfilt(distant, q, axis=0)
            save(0.8 * finish(hall(far[int(0.019 * RATE):], 0.9, rng), 2.0, 24), OUT / "sons" / f"tir_adverse_{n}.wav")


if __name__ == "__main__":
    people(Path(sys.argv[1]))
    sounds(Path(sys.argv[2]))
