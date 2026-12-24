"""Fait jouer les paroles du hall (agresseurs, otages et témoins, policiers) par des voix de synthèse, inventées d'après une description :
personne n'est imité.

Usage : python tools/assets/voix_hall.py <dossier de travail> [voix...]
Le dossier contient le modèle Qwen3-TTS 1.7B-VoiceDesign (Apache 2.0) dans modele/. Demande qwen-tts, soundfile, scipy et ffmpeg. Chaque
émotion est jouée d'une traite, puis découpée aux instants donnés dans « cuts » : une prise refaite est à réécouter et à recouper.
"""
import sys
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import butter, resample_poly, sosfiltfilt

from sons import OUT, RATE, save
from voix import alone

SHOUTS = ("Reculez ou je tire ! ... Je vais tirer, je vous préviens ! ... Vous l'aurez voulu ! ... Personne ne bouge ! ... N'approchez pas ! ... "
          "Arrête de bouger ! ... Tiens-toi tranquille ! ... Lâche ton arme !",
          ["recule", "tirer", "voulu", "personne", "approche", "bouge", "tranquille", "arme"])
YIELDS = "Attendez, attendez... Tirez pas. ... Je voulais pas ça... ... C'est bon, c'est bon, je me rends.", ["attendez", "voulais", "rends"]
FEARS = ("Aidez-moi, s'il vous plaît ! ... Lâchez-moi ! ... Ne tirez pas ! ... Allô ? Il y a des coups de feu, venez vite !",
         ["aidez", "lachez", "pitie", "allo"])
POLICE = "Police ! Ne tirez pas ! ... Police ! Restez à terre !", ["police", "terre"]
ANGRY = " crie des menaces, furieux, sous tension extrême, voix forte et agressive, phrases courtes et sèches, jeu d'acteur réaliste."
BROKEN = ". Voix qui tremble, au bord des larmes, essoufflée, abattue, parle bas, il hésite et renonce, jeu d'acteur réaliste."
SCARED = ", souffle court, {} supplie, panique réelle, jeu d'acteur réaliste."
ORDERS = " crie des ordres d'une voix forte, ferme et maîtrisée."
A, B, F = ("Homme français de trente ans, voix grave et rauque", "Homme français de quarante ans, voix de baryton, un peu nasale",
           "Femme française de trente ans, voix grave et dure")
# voix -> prises : (texte et phrases, description, tirage au sort, instants des coupes entre les phrases).
VOICES = {
    "agresseur_a": [(SHOUTS, A + ". Il" + ANGRY, 2, (1.5, 3.7, 5.3, 7.0, 8.5, 10.0, 11.7)), (YIELDS, A + BROKEN, 3, (3.2, 4.9))],
    "agresseur_b": [(SHOUTS, B + ". Il" + ANGRY, 1, (1.35, 3.55, 4.85, 6.12, 7.2, 8.48, 9.9)), (YIELDS, B + BROKEN, 1, (2.5, 4.6))],
    "agresseur_f": [(SHOUTS, F + ". Elle" + ANGRY, 1, (1.85, 3.95, 5.6, 7.3, 8.7, 10.4, 13.0)), (YIELDS, F + BROKEN.replace("il ", "elle "), 1, (2.0, 3.55))],
    "civil_m": [(FEARS, "Homme français de quarante ans, terrorisé, voix qui tremble" + SCARED.format("il"), 1, (1.35, 2.1, 3.2))],
    "civil_f": [(FEARS, "Femme française de trente ans, terrorisée, voix qui tremble" + SCARED.format("elle"), 2, (1.95, 3.8, 6.0))],
    "police_m": [(POLICE, "Homme français de quarante ans, policier en intervention. Il" + ORDERS, 2, (2.6,))],
    "police_f": [(POLICE, "Femme française de trente-cinq ans, policière en intervention. Elle" + ORDERS, 2, (2.1,))],
}
LEVEL = .22                # niveau de chaque phrase
RISE = .7                  # dB par ms : au-delà, sur haut-parleurs, le micro prendrait un « t » ou un « p » pour un tir


def play(work, name, i, text, who, seed):
    """La prise, jouée si elle manque."""
    path = work / "hall" / f"{name}_{i + 1}.wav"
    if not path.exists():
        import torch
        from qwen_tts import Qwen3TTSModel
        m = Qwen3TTSModel.from_pretrained(str(work / "modele"), device_map="cpu", dtype=torch.bfloat16)
        torch.manual_seed(seed)
        x, rate = m.generate_voice_design(text=text, language="French", instruct=who, max_new_tokens=380)
        path.parent.mkdir(exist_ok=True)
        sf.write(path, x[0], rate)
    return sf.read(path)


def soften(x):
    """Les attaques des consonnes, au-dessus de 1 kHz, montent moins vite."""
    hi = sosfiltfilt(butter(2, 1000, "high", fs=RATE, output="sos"), x)
    n = RATE // 1000
    loud = np.abs(np.pad(hi, (0, -len(hi) % n))).reshape(-1, n).max(1) + 1e-5
    ceil = loud.copy()
    for i in range(1, len(ceil)):
        ceil[i] = min(ceil[i], max(ceil[i - 1], loud.max() * .012) * 10 ** (RISE / 20))
    gain = np.interp(np.arange(len(x)), np.arange(len(loud)) * n + n / 2, ceil / loud)
    return x - hi + hi * gain


def even(x):
    x = soften(x)
    x = LEVEL * x / np.percentile(np.sqrt(np.convolve(x ** 2, np.ones(4800) / 4800, "same")), 90)
    return x if np.abs(x).max() < .8 else np.tanh(x / .8) * .8


def main(work, names):
    for name in names or VOICES:
        for i, ((text, lines), who, seed, cuts) in enumerate(VOICES[name]):
            x, rate = play(work, name, i, text, who, seed)
            edges = [0, *(int(c * rate) for c in cuts), len(x)]
            for line, a, b in zip(lines, edges, edges[1:]):
                y = even(alone(resample_poly(x[a:b], RATE, rate)))
                save(np.stack((y, y), 1), OUT / "voix_hall" / name / f"{line}.ogg", 4)


if __name__ == "__main__":
    main(Path(sys.argv[1]), sys.argv[2:])
