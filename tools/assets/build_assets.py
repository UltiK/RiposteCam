"""Prépare les textures des personnages à partir de Microsoft Rocketbox, déjà cloné.

Usage : python tools/assets/build_assets.py <microsoft-rocketbox>
Puis   : godot --headless --path game --import
         godot --headless --path game --script ../tools/assets/bake_animations.gd -- <microsoft-rocketbox>
Demande pillow. Voir aussi sons.py et decors.py. Le résultat est versionné : à relancer seulement pour changer les ressources.
Un personnage déjà préparé n'est pas refait : effacer son dossier pour le reprendre.
"""
import sys
from pathlib import Path

from PIL import Image

OUT = Path(__file__).resolve().parents[2] / "game" / "assets"
# Le jeu lit m ou f sur la première lettre du dossier : Business_Male_02 devient male_business_02.
PEOPLE = ["male_adult_01", "male_adult_05", "male_adult_08", "male_adult_14", "male_adult_18",
          "female_adult_01", "female_adult_05", "female_adult_11",
          "male_adult_07", "male_adult_10", "male_adult_13", "male_adult_16", "male_adult_20", "female_adult_03", "female_adult_07",
          "male_pilot_01", "male_security_01"]
PASSERS = ["male_adult_03", "male_adult_12", "male_business_02", "female_adult_09", "female_adult_14", "female_business_01"]
PAINTED = ["male_adult_03"]      # ses mèches découpées ressemblent à des griffures : la chevelure peinte suffit


def source(name):
    sex, job, n = name.title().split("_")
    return f"Adults/{sex}_{job}_{n}" if job == "Adult" else f"Professions/{job}_{sex}_{n}"


def people(src):
    for name in PEOPLE + PASSERS:
        dst = OUT / "personnages" / name
        if dst.exists():
            continue
        dst.mkdir(parents=True)
        folder = src / "Assets/Avatars" / source(name)
        for tga in sorted((folder / "Textures").glob("*.tga")):
            kind = tga.stem.split("_", 1)[1]            # body_color, head_normal, opacity_color...
            if "wrinkle" in kind or kind.endswith("specular"):
                continue
            img = Image.open(tga)
            if kind.startswith("opacity"):
                img = Image.new("RGBA", (8, 8)) if name in PAINTED else img.resize((512, 512), Image.LANCZOS)
                img.save(dst / f"{kind}.png", optimize=True)
            else:
                side = 512 if name in PASSERS and kind != "body_color" else 1024      # les passants restent à plus de 7 m
                img.convert("RGB").resize((side, side), Image.LANCZOS).save(dst / f"{kind}.jpg", quality=88)


if __name__ == "__main__":
    people(Path(sys.argv[1]))
