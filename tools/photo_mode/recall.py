"""Part des vraies photos de pistolets réservées au test où le réseau signale une arme. Usage : recall.py [modele.onnx]"""
import json
import sys
from pathlib import Path

import cv2
import numpy as np

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "src"))
from ripostecam.photo import MIN_PRESENT, MODEL, SIZE, session

net, d = session(sys.argv[1] if len(sys.argv) > 1 else MODEL), ROOT / "data/pistolets"
p = []
for name, boxes in sorted(json.loads((d / "boites.json").read_text()).items())[-80:]:
    im, b = cv2.imread(str(d / f"{name}.jpg")), boxes[0]
    k = SIZE / (1.4 * max(b[2] - b[0], b[3] - b[1]))
    M = np.float32([[k, 0, 96 - k * (b[0] + b[2]) / 2], [0, k, 96 - k * (b[1] + b[3]) / 2]])
    v = cv2.warpAffine(im, M, (SIZE, SIZE), flags=cv2.INTER_AREA, borderMode=cv2.BORDER_REPLICATE)
    p.append(float(net.run(None, {"image": v[:, :, ::-1].transpose(2, 0, 1)[None].astype(np.float32) / 255})[2][0]))
print(f"arme signalée sur {np.mean(np.array(p) > MIN_PRESENT):.0%} des {len(p)} vraies photos")
