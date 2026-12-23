# RiposteCam

Simulateur d'entraînement local : une caméra suit l'arme d'airsoft, un micro détecte le tir à sec.
En développement : **pas encore de jeu**, uniquement les briques de suivi.

```bash
python3 -m venv .venv && source .venv/bin/activate && pip install -e ".[dev]" pillow
```

- Tests : `python -m pytest -s`
- Latence écran + caméra, caméra pointée vers l'écran : `python tools/measure_latency.py --camera 0 --fps 60`
- Marqueurs : imprimer `docs/marqueurs-a4.pdf` à 100 %, plier à 90°, fixer 13 mm sous le rail, arête vers l'écran (voir `docs/montage-marqueurs.png`)
- Précision théorique : `docs/phase0-precision.md`
