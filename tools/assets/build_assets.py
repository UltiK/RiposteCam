"""Prépare les textures des personnages à partir de Microsoft Rocketbox, déjà cloné.

Usage : python tools/assets/build_assets.py <microsoft-rocketbox>
Puis   : godot --headless --path game --import
         godot --headless --path game --script ../tools/assets/bake_animations.gd -- <microsoft-rocketbox>
Demande pillow. Voir aussi sons.py et decors.py. Le résultat est versionné : à relancer seulement pour changer les ressources.
"""
import sys
from pathlib import Path

from PIL import Image

OUT = Path(__file__).resolve().parents[2] / "game" / "assets"
PEOPLE = ["Male_Adult_01", "Male_Adult_05", "Male_Adult_08", "Male_Adult_14", "Male_Adult_18",
          "Female_Adult_01", "Female_Adult_05", "Female_Adult_11"]


def people(src):
    for name in PEOPLE:
        dst = OUT / "personnages" / name.lower()
        dst.mkdir(parents=True, exist_ok=True)
        folder = src / "Assets/Avatars/Adults" / name
        for tga in sorted((folder / "Textures").glob("*.tga")):
            kind = tga.stem.split("_", 1)[1]            # body_color, head_normal, opacity_color...
            if "wrinkle" in kind or kind.endswith("specular"):
                continue
            img = Image.open(tga)
            if kind.startswith("opacity"):
                img.resize((512, 512), Image.LANCZOS).save(dst / f"{kind}.png", optimize=True)
            else:
                img.convert("RGB").resize((1024, 1024), Image.LANCZOS).save(dst / f"{kind}.jpg", quality=88)


if __name__ == "__main__":
    people(Path(sys.argv[1]))
