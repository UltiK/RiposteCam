"""Fait dire les ordres de l'instructeur du stand de tir par une voix de synthèse, inventée d'après une description : personne n'est imité.

Usage : python tools/assets/voix.py <dossier de travail>
Le dossier contient deux modèles Qwen3-TTS (Apache 2.0) : modele/ (1.7B-VoiceDesign), qui invente la voix, et base/ (0.6B-Base), qui la garde
d'un ordre à l'autre. Demande qwen-tts, soundfile, scipy et ffmpeg (librubberband). Les prises restent dans le dossier : seules celles qui manquent sont
refaites, une dizaine de minutes sur 4 cœurs. D'une prise à l'autre, le ton change : écoutez-les, puis choisissez dans KEPT.
"""
import subprocess
import sys
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import butter, fftconvolve, resample_poly, sosfiltfilt

from sons import OUT, PLACES, RATE, response, rms, save

WHO = ("Homme français d'une quarantaine d'années, instructeur de tir sportif. Voix grave, ferme et calme, autorité naturelle, articulation "
       "nette, débit posé. Il parle fort, pour être entendu dans un stand de tir.")
TRIAL = "Tireur, êtes-vous prêt ?"
SAID = {"chargez": "Chargez et tenez-vous prêt.", "pret": "Êtes-vous prêt ?", "attention": "Attention.",
        "tetes_torses": "Deux têtes, deux torses.", "cinq_torses": "Cinq au torse.", "deux_tirs": "Deux tirs.",
        "torses_tete": "Deux torses, une tête.", "rechargement": "Deux torses, rechargez, deux torses.",
        "etui": "Arme à l'étui.", "faux_depart": "Faux départ.", "cessez": "Cessez le tir."}
ECHO = .4                  # niveau de l'écho du stand par rapport à la voix
LEVEL = .16                # niveau de la voix
DEEPER = .87, .95          # hauteur de la voix, puis taille de la gorge, par rapport aux prises : un peu plus grave
KEPT = {"chargez": 2, "attention": 2, "deux_tirs": 2, "torses_tete": 2, "faux_depart": 2, "cessez": 2, "cinq_torses": 3}      # sinon, la 1


def model(path):
    import torch
    from qwen_tts import Qwen3TTSModel
    return Qwen3TTSModel.from_pretrained(str(path), device_map="cpu", dtype=torch.bfloat16)


def invent(work):
    """La voix elle-même, sur une courte phrase."""
    import torch
    torch.manual_seed(1)
    x, rate = model(work / "modele").generate_voice_design(text=TRIAL, language="French", instruct=WHO)
    sf.write(work / "voix.wav", x[0], rate)


def say(work, seed):
    """Tous les ordres, dits par cette voix."""
    import torch
    m = model(work / "base")
    voice = m.create_voice_clone_prompt(ref_audio=str(work / "voix.wav"), ref_text=TRIAL)
    torch.manual_seed(seed)
    said, rate = m.generate_voice_clone(text=list(SAID.values()), language=["French"] * len(SAID), voice_clone_prompt=voice, max_new_tokens=90)
    (work / str(seed)).mkdir(exist_ok=True)
    for key, x in zip(SAID, said):
        sf.write(work / str(seed) / f"{key}.wav", x, rate)


def alone(x):
    """La phrase sans le silence qui l'entoure."""
    x = sosfiltfilt(butter(2, 80, "high", fs=RATE, output="sos"), x)
    level = np.sqrt(np.convolve(x ** 2, np.ones(960) / 960, "same"))
    on = np.flatnonzero(level > level.max() * 10 ** (-36 / 20))
    x = x[max(on[0] - int(.02 * RATE), 0):on[-1] + int(.06 * RATE)].copy()
    n = int(.015 * RATE)
    x[:n] *= np.linspace(0, 1, n)
    x[-n:] *= np.linspace(1, 0, n)
    return x


def deeper(x):
    """Voix plus grave, au même débit. La gorge change moins que la note : sinon, on entend un ralenti."""
    pitch, throat = DEEPER
    steps = f"rubberband=pitch={throat}:formant=shifted:pitchq=quality,rubberband=pitch={pitch / throat}:formant=preserved:pitchq=quality"
    raw = ["-f", "f32le", "-ar", str(RATE), "-ac", "1"]
    out = subprocess.run(["ffmpeg", "-v", "error", *raw, "-i", "-", "-af", steps, *raw, "-"], input=np.pad(x, (0, RATE // 4)).astype("<f4").tobytes(),
                         capture_output=True, check=True).stdout
    return np.frombuffer(out, "<f4").astype(float)


def placed(x, rng):
    """L'instructeur se tient derrière l'épaule droite du tireur : sa voix, puis l'écho du stand. Toutes les phrases ont le même niveau."""
    loud = np.sqrt(np.convolve(x ** 2, np.ones(4800) / 4800, "same"))
    x = LEVEL * x / np.percentile(loud, 90)
    y = np.pad(np.stack((.8 * np.roll(x, 12), x), 1), ((0, int(.7 * RATE)), (0, 0)))
    far = fftconvolve(y, response(dict(PLACES["stand"], length=1.2), rng), axes=0)[:len(y)]
    far *= ECHO * rms(y) / rms(far)
    k = int(.3 * RATE)
    far[-k:] *= np.linspace(1, 0, k)[:, None]
    y = y + far
    return y if np.abs(y).max() < .8 else np.tanh(y / .8) * .8


def main(work):
    if not (work / "voix.wav").exists():
        invent(work)
    for s in {1, *KEPT.values()}:
        if not (work / str(s)).exists():
            say(work, s)
    for i, key in enumerate(SAID):
        x, rate = sf.read(work / str(KEPT.get(key, 1)) / f"{key}.wav")
        save(placed(alone(deeper(resample_poly(x, RATE, rate))), np.random.default_rng(i)), OUT / f"voix_{key}.ogg", 4)


if __name__ == "__main__":
    main(Path(sys.argv[1]))
