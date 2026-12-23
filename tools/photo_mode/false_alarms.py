"""Mesure les fausses détections sur de vraies photos sans arme, jamais vues à l'entraînement."""
import sys
from pathlib import Path

import cv2

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "src"))
from ripostecam.geometry import Camera
from ripostecam.photo import MODEL, PhotoTracker

model = Path(sys.argv[1]) if len(sys.argv) > 1 else MODEL
n = int(sys.argv[2]) if len(sys.argv) > 2 else 40
cam, bad, frames = Camera.from_fov(1280, 720, 70), 0, 0
files = [p for p in sorted((ROOT / "data/decors").glob("*.jpg")) if int(p.stem) >= 1350][:n]
for p in files:
    im, tr = cv2.resize(cv2.imread(str(p)), (1280, 720)), PhotoTracker(cam, model)
    hits = sum(tr.track(im) is not None for _ in range(25))
    bad += hits > 0
    frames += hits
print(f"{bad} photos sur {len(files)} avec au moins une fausse détection, {frames / (25 * max(len(files), 1)):.1%} des images")
