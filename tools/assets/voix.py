"""Fait dire les ordres du stand de tir par des voix de synthèse, inventées d'après une description : personne n'est imité.

Usage : python tools/assets/voix.py <dossier de travail> [voix...]
Le dossier contient deux modèles Qwen3-TTS (Apache 2.0) : modele/ (1.7B-VoiceDesign), qui invente une voix, et base/ (0.6B-Base), qui la garde
d'un ordre à l'autre. Demande qwen-tts, soundfile, scipy et ffmpeg. Les prises restent dans le dossier : seules celles qui manquent sont
refaites, quelques minutes par voix sur 4 cœurs. D'une prise à l'autre, le ton change : écoutez-les, puis choisissez dans « kept ».
"""
import sys
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import butter, fftconvolve, resample_poly, sosfiltfilt

from sons import OUT, PLACES, RATE, response, rms, save

TRIAL = "Tireur, chargez et tenez-vous prêt. Êtes-vous prêt ? Attention."
# who : description ; seed : tirage au sort de la voix ; kept : prise gardée de chaque ordre, sinon la 1.
VOICES = {
    "homme_b": {
        "who": "Homme français d'une cinquantaine d'années, voix de basse, naturellement très grave et profonde, timbre chaud et riche, poitrine "
               "large. Calme, sobre, autorité tranquille, débit posé, intonation naturelle de tous les jours.",
        "seed": 1, "kept": {"cessez": 3, "rechargement": 2, "deux_tirs": 3, "etui": 3, "torses_tete": 3, "attention": 3, "chargez": 3, "faux_depart": 3}},
    "homme_c": {
        "who": "A mature French man with a very deep, low-pitched bass voice, warm chest resonance, calm and authoritative range instructor, "
               "natural conversational delivery, falling intonation.",
        "seed": 1, "kept": {"tetes_torses": 3, "rechargement": 3, "pret": 2, "deux_tirs": 2, "etui": 2, "torses_tete": 2, "attention": 2, "cinq_torses": 3, "chargez": 2}},
    "femme_b": {
        "who": "Femme française de trente-cinq ans, monitrice de tir sportif. Voix de femme claire, calme et énergique, chaleureuse mais "
               "directive, diction précise, intonation naturelle.",
        "seed": 2, "kept": {"tetes_torses": 3, "deux_tirs": 2, "torses_tete": 3, "attention": 2, "cinq_torses": 2, "chargez": 3, "faux_depart": 3}},
    "femme_c": {
        "who": "Femme française d'une quarantaine d'années, instructrice de tir de la police. Voix de femme plutôt grave, ferme, posée et "
               "assurée, articulation nette, ton professionnel et naturel.",
        "seed": 2, "kept": {"cessez": 3, "rechargement": 2, "deux_tirs": 3, "etui": 2, "attention": 2, "cinq_torses": 2}},
}
SAID = {"chargez": "Chargez et tenez-vous prêt.", "pret": "Êtes-vous prêt ?", "attention": "Attention.",
        "tetes_torses": "Deux têtes, deux torses.", "cinq_torses": "Cinq au torse.", "deux_tirs": "Deux tirs.",
        "torses_tete": "Deux torses, une tête.", "rechargement": "Deux torses, rechargez, deux torses.",
        "etui": "Arme à l'étui.", "faux_depart": "Faux départ.", "cessez": "Cessez le tir."}
ECHO = .4                  # niveau de l'écho du stand par rapport à la voix
LEVEL = .16                # niveau de la voix


def model(path):
    import torch
    from qwen_tts import Qwen3TTSModel
    return Qwen3TTSModel.from_pretrained(str(path), device_map="cpu", dtype=torch.bfloat16)


def invent(work, name, v):
    """La voix elle-même, sur une courte phrase."""
    import torch
    torch.manual_seed(v["seed"])
    x, rate = model(work / "modele").generate_voice_design(text=TRIAL, language="French", instruct=v["who"])
    (work / name).mkdir(exist_ok=True)
    sf.write(work / name / "voix.wav", x[0], rate)


def say(work, name, v, take):
    """Tous les ordres, dits par cette voix."""
    import torch
    m = model(work / "base")
    voice = m.create_voice_clone_prompt(ref_audio=str(work / name / "voix.wav"), ref_text=TRIAL)
    torch.manual_seed(take)
    said, rate = m.generate_voice_clone(text=list(SAID.values()), language=["French"] * len(SAID), voice_clone_prompt=voice, max_new_tokens=90)
    (work / name / str(take)).mkdir(exist_ok=True)
    for key, x in zip(SAID, said):
        sf.write(work / name / str(take) / f"{key}.wav", x, rate)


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


def main(work, names):
    for name in names or VOICES:
        v = VOICES[name]
        if not (work / name / "voix.wav").exists():
            invent(work, name, v)
        for take in {1, *v["kept"].values()}:
            if not (work / name / str(take)).exists():
                say(work, name, v, take)
        for i, key in enumerate(SAID):
            x, rate = sf.read(work / name / str(v["kept"].get(key, 1)) / f"{key}.wav")
            save(placed(alone(resample_poly(x, RATE, rate)), np.random.default_rng(i)), OUT / "voix" / name / f"{key}.ogg", 4)


if __name__ == "__main__":
    main(Path(sys.argv[1]), sys.argv[2:])
