"""Compare les deux modes sur des vues webcam 1080p de synthèse. Usage : evaluate.py <dossier three> [images par distance]"""
import json
import subprocess
import sys
import time
from pathlib import Path

import cv2
import numpy as np

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "src"))
from ripostecam.geometry import Camera, aim_pose, camera_in_screen, hit_screen
from ripostecam.marker import MarkerTracker
from ripostecam.photo import PhotoTracker

three, n = sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 20
out = ROOT / "data" / "evaluation"
rng, screen, poses, truth = np.random.default_rng(11), camera_in_screen((0, -0.2, 0), 8), [], []
for d in (1.0, 1.5, 2.0, 3.0):
    for i in range(n):
        target = rng.uniform([-0.3, -0.17], [0.3, 0.17])
        w = aim_pose(np.array([0.03, 0.0, -d]) + rng.uniform(-0.12, 0.12, 3), target, rng.uniform(-6, 6))
        p = screen.inv() @ w
        for plate in (True, False):
            poses.append({"R": p.R.tolist(), "t": p.t.tolist(), "plate": plate, "gun": True})
            truth.append((d, target, plate))
out.mkdir(parents=True, exist_ok=True)
(out / "poses.json").write_text(json.dumps(poses))
subprocess.run(["node", str(Path(__file__).parent / "render.js"), three, str(out), str(out / "poses.json")], check=True)
cam, res, ms = Camera.from_fov(1920, 1080, 70), {}, []
for k, (d, target, plate) in enumerate(truth):
    img = cv2.imread(str(out / f"{k:04d}.jpg"))
    img = np.clip(cv2.GaussianBlur(img, (0, 0), 0.6) + rng.normal(0, 3, img.shape), 0, 255).astype(np.uint8)
    for mode in (("marqueurs", "photo") if plate else ("photo",)):
        tr = MarkerTracker(cam) if mode == "marqueurs" else PhotoTracker(cam)
        pose = None
        for _ in range(1 if mode == "marqueurs" else 25):   # le mode photo balaie l'image en plusieurs fois
            pose = tr.track(cv2.cvtColor(img, cv2.COLOR_BGR2GRAY) if mode == "marqueurs" else img)
            if pose is not None:
                break
        if mode == "photo" and pose is not None:
            a = time.perf_counter()
            pose = tr.track(img) or pose
            ms.append(time.perf_counter() - a)
        h = hit_screen(screen @ pose) if pose is not None else None
        res.setdefault((mode, plate, d), []).append(None if h is None else h - target)
print("mode, planche montée, distance : trouvée, erreur médiane, p95, puis médiane sans le biais constant (cm)")
for key, v in sorted(res.items(), key=str):
    e = np.array([x for x in v if x is not None])
    if len(e) == 0:
        print(*key, ": jamais trouvée")
        continue
    a, b = np.linalg.norm(e, axis=1), np.linalg.norm(e - np.median(e, 0), axis=1)
    print(f"{key[0]:10s} {str(key[1]):5s} {key[2]} m : {len(e)}/{len(v)}  {100 * np.median(a):5.1f} {100 * np.percentile(a, 95):5.1f}  {100 * np.median(b):5.1f}")
print(f"mode photo : {1000 * np.median(ms):.1f} ms par image")
