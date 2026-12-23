"""Télécharge de vraies photos (Open Images, CC-BY 2.0) pour les décors et les contre-exemples.

Usage : python tools/photo_mode/backgrounds.py [nombre]
"""
import csv
import io
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import cv2
import numpy as np

LIST = "https://storage.googleapis.com/openimages/2018_04/validation/validation-images-with-rotation.csv"
IMG = "https://open-images-dataset.s3.amazonaws.com/validation/{}.jpg"
out = Path(__file__).parents[2] / "data" / "decors"
n = int(sys.argv[1]) if len(sys.argv) > 1 else 1500
out.mkdir(parents=True, exist_ok=True)
rows = list(csv.DictReader(io.TextIOWrapper(urllib.request.urlopen(LIST, timeout=60), "utf-8")))
ids = [r["ImageID"] for r in rows][:: max(1, len(rows) // n)][:n]


def get(k):
    i, name = k
    try:
        d = urllib.request.urlopen(IMG.format(name), timeout=20).read()
        im = cv2.imdecode(np.frombuffer(d, np.uint8), 1)
        s = 512 / min(im.shape[:2])
        cv2.imwrite(str(out / f"{i}.jpg"), cv2.resize(im, None, fx=s, fy=s, interpolation=cv2.INTER_AREA)[:700, :700], [1, 90])
        return True
    except Exception:
        return False


with ThreadPoolExecutor(16) as ex:
    print(sum(ex.map(get, enumerate(ids))), "images")
