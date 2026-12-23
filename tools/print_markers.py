"""Crée la planche A4 des marqueurs. Usage : python tools/print_markers.py [sortie.pdf]"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).parents[1] / "src"))
from ripostecam.weapon import marker_sheet

DPI = 600
mm = lambda v: int(round(v / 25.4 * DPI))


def font(size):
    for name in ("DejaVuSans.ttf", "LiberationSans-Regular.ttf", "Arial.ttf", "arial.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            pass
    return ImageFont.load_default(size)


page = Image.new("L", (mm(210), mm(297)), 255)
draw = ImageDraw.Draw(page)
sheet = Image.fromarray(marker_sheet(dpi=DPI))
x, y = (page.width - sheet.width) // 2, mm(40)
page.paste(sheet, (x, y))
draw.rectangle([x - 2, y - 2, x + sheet.width + 1, y + sheet.height + 1], outline=150, width=2)
x0, yr = mm(55), mm(135)
draw.line([x0, yr, x0 + mm(100), yr], fill=0, width=6)
for k in range(11):
    draw.line([x0 + mm(10 * k), yr - mm(3), x0 + mm(10 * k), yr], fill=0, width=6)
draw.text((x0, yr + mm(3)), "Cette règle doit mesurer exactement 100 mm. Imprimer à 100 %, papier mat.", fill=0, font=font(mm(3.2)))
draw.text((x0 - mm(20), yr + mm(12)), "Découper le cadre gris, plier au centre à 90°, arête vers l'écran.", fill=0, font=font(mm(3.2)))
out = sys.argv[1] if len(sys.argv) > 1 else "docs/marqueurs-a4.pdf"
page.save(out, resolution=DPI)
print(out)
