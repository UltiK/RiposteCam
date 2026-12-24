"""Volume des voix du hall au fil du temps, pour que la bouche des personnages les suive.

Usage : python tools/assets/bouches.py      -> game/assets/sons/bouches.json
Demande ffmpeg et numpy. 30 valeurs par seconde, de 0 à 255, en base 64.
"""
import base64
import json
import subprocess
from pathlib import Path

import numpy as np

SOUNDS = Path(__file__).resolve().parents[2] / "game" / "assets" / "sons"
RATE = 30
out = {}
for f in sorted((SOUNDS / "voix_hall").glob("*/*.ogg")):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(f), "-ac", "1", "-ar", "24000", "-f", "f32le", "-"], capture_output=True, check=True).stdout
    x = np.frombuffer(raw, "<f4")
    n = 24000 // RATE
    x = np.pad(x, (0, -len(x) % n)).reshape(-1, n)
    e = np.sqrt((x ** 2).mean(1))
    e = np.clip(e / np.percentile(e, 92), 0, 1) ** .7
    e[e < .12] = 0
    out[f"{f.parent.name}/{f.stem}"] = base64.b64encode((np.append(e, 0) * 255).astype(np.uint8).tobytes()).decode()
(SOUNDS / "bouches.json").write_text(json.dumps(out) + "\n")
print(len(out), "voix")
