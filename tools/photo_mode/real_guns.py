"""Vraies photos de pistolets (Open Images, CC-BY 2.0) : exemples positifs pour la présence de l'arme.

Sans elles, le réseau apprend « photo réelle = pas d'arme ». Écrit data/pistolets/*.jpg et boites.json.
"""
import csv
import json
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import cv2
import numpy as np

LABEL = "/m/0gxl3"  # Handgun
SETS = {"validation": "v5/validation-annotations-bbox.csv", "test": "v5/test-annotations-bbox.csv",
        "train": "v6/oidv6-train-annotations-bbox.csv"}
out = Path(__file__).parents[2] / "data" / "pistolets"
out.mkdir(parents=True, exist_ok=True)
found = {}
for split, path in SETS.items():
    r = urllib.request.urlopen("https://storage.googleapis.com/openimages/" + path, timeout=60)
    head = r.readline().decode().strip().split(",")
    tail, key = b"", LABEL.encode()
    while chunk := r.read(1 << 24):
        chunk = tail + chunk
        cut = chunk.rfind(b"\n") + 1
        chunk, tail = chunk[:cut], chunk[cut:]
        i = chunk.find(key)
        while i >= 0:
            a, b = chunk.rfind(b"\n", 0, i) + 1, chunk.find(b"\n", i)
            d = dict(zip(head, next(csv.reader([chunk[a:b].decode()]))))
            if d["IsDepiction"] != "1" and d["IsGroupOf"] != "1":
                found.setdefault((split, d["ImageID"]), []).append([float(d[k]) for k in ("XMin", "YMin", "XMax", "YMax")])
            i = chunk.find(key, b)
    print(split, len(found), "images", flush=True)


def get(k):
    split, name = k
    try:
        d = urllib.request.urlopen(f"https://open-images-dataset.s3.amazonaws.com/{split}/{name}.jpg", timeout=20).read()
        im = cv2.imdecode(np.frombuffer(d, np.uint8), 1)
        h, w = im.shape[:2]
        boxes = [[b[0] * w, b[1] * h, b[2] * w, b[3] * h] for b in found[k] if (b[2] - b[0]) * w > 50 and (b[3] - b[1]) * h > 30]
        if not boxes:
            return None
        cv2.imwrite(str(out / f"{name}.jpg"), im, [1, 90])
        return name, boxes
    except Exception:
        return None


with ThreadPoolExecutor(16) as ex:
    ok = dict(x for x in ex.map(get, list(found)[:1500]) if x)
(out / "boites.json").write_text(json.dumps(ok))
print(len(ok), "photos,", sum(map(len, ok.values())), "pistolets")
