"""Réglages persistants : caméra, écran, calibrations, signature sonore du tir."""
import json
from dataclasses import asdict, dataclass, field
from pathlib import Path

DEFAULT = Path("config.json")


@dataclass
class Config:
    camera: int = 0
    width: int = 1920
    height: int = 1080
    fps: int = 60
    hfov_deg: float = 70.0
    fold_deg: float = 90.0              # pli réel de la planche, mesuré par « ripostecam support »
    fold_margin_mm: float = 6.0         # du bord noir des marqueurs à l'arête du pli, idem
    camera_delay_ms: float = 30.0       # délai capture -> réception, voir tools/measure_latency.py
    display_delay_ms: float = 25.0      # sert à prédire le point affiché
    microphone: int | None = None       # numéro du micro ; sans lui, le programme choisit
    sensitivity: str = "normale"        # du micro : basse, normale ou haute
    screen_w_m: float = 0.60
    screen_h_m: float = 0.34
    mode: str = "auto"                  # marqueurs, photo ou auto
    calibrations: dict = field(default_factory=dict)
    clicks: dict = field(default_factory=dict)      # son de vos tirs, par nom de micro

    @staticmethod
    def load(path=DEFAULT):
        p = Path(path)
        d = json.loads(p.read_text()) if p.exists() else {}
        return Config(**{k: v for k, v in d.items() if k in Config.__dataclass_fields__})

    def save(self, path=DEFAULT):
        Path(path).write_text(json.dumps(asdict(self), indent=1))
