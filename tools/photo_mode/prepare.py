"""Écrit data/keypoints.json et les images de marqueurs lues par render.html."""
import json
import sys
from pathlib import Path

import cv2
import numpy as np

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "src"))
from ripostecam import weapon

data = ROOT / "data"
data.mkdir(exist_ok=True)
json.dump({"xyz": weapon.KEYPOINT_XYZ.tolist(), "panels": {i: c.tolist() for i, c in weapon.chevron(size=0.072, margin=0.0).items()}},
          open(data / "keypoints.json", "w"))
for i in (0, 1):
    im = np.full((720, 720), 255, np.uint8)
    im[60:660, 60:660] = cv2.aruco.generateImageMarker(weapon.DICT, i, 600)
    cv2.imwrite(str(data / f"tag{i}.png"), im)
