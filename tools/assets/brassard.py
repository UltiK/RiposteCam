"""Brassard « POLICE » des policiers en civil du hall : les lettres en blanc sur noir, colorées par traces.gdshader.

    python tools/assets/brassard.py        # écrit game/assets/personnages/brassard.png ; il faut Pillow et la police FreeSans
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

WIDE, TALL = 512, 256
OUT = Path(__file__).parents[2] / "game/assets/personnages/brassard.png"

image = Image.new("L", (WIDE, TALL), 0)
draw = ImageDraw.Draw(image)
font = ImageFont.truetype("FreeSansBold.ttf", 118)
draw.text((WIDE / 2, TALL / 2), "POLICE", 255, font, "mm")
for y in (0, TALL - 12):
    draw.rectangle((0, y, WIDE, y + 12), 90)      # ourlets
image.save(OUT)
