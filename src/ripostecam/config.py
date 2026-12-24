"""Réglages persistants : caméra, écran, calibrations, signature sonore du tir."""
import json
import math
from dataclasses import asdict, dataclass, field
from pathlib import Path

import numpy as np

from .devices import clean
from .geometry import Pose

DEFAULT = Path("config.json")
PER_CAMERA = "width", "height", "hfov_deg", "camera_delay_ms", "rotation", "calibrations", "screen", "screens"      # chaque caméra garde les siens


@dataclass
class Config:
    camera: int = 0
    camera_wanted: str = ""             # nom de la caméra choisie dans le jeu ; vide : le numéro ci-dessus
    camera_name: str = ""               # celle à qui appartiennent les réglages PER_CAMERA ci-dessous
    cameras: dict = field(default_factory=dict)     # les mêmes réglages, pour les autres caméras
    rotation: int = 0                   # degrés, sens des aiguilles d'une montre, pour remettre l'image droite
    width: int = 1920
    height: int = 1080
    fps: int = 60
    hfov_deg: float = 70.0
    fold_deg: float = 90.0              # pli réel de la planche, mesuré par « ripostecam support »
    fold_margin_mm: float = 6.0         # du bord noir des marqueurs à l'arête du pli, idem
    camera_delay_ms: float = 30.0       # délai capture -> réception, voir tools/measure_latency.py
    display_delay_ms: float = 25.0      # sert à prédire le point affiché
    microphone: int | str | None = None      # nom du micro, ou son numéro ; sans lui, le programme choisit
    sensitivity: str = "normale"        # du micro : basse, normale ou haute
    screen_w_m: float = 0.60
    screen_h_m: float = 0.34
    mode: str = "auto"                  # marqueurs, photo ou auto
    render: str = "simple"              # rendu du jeu : simple ou avance
    calibrations: dict = field(default_factory=dict)
    screen: str = ""                    # écran auquel elles appartiennent, nommé par le jeu
    screens: dict = field(default_factory=dict)     # celles des autres écrans
    clicks: dict = field(default_factory=dict)      # son de vos tirs, par nom de micro

    # Donnés sur la ligne de commande ; sans type, ce ne sont pas des champs et ils ne sont pas enregistrés.
    asked = {}              # réglages de caméra
    asked_camera = None     # numéro
    asked_size = None       # largeur, hauteur
    shown_on = ""           # écran où est le jeu

    def settings_of(self, name, index):
        """Réglages PER_CAMERA de cette caméra ; ceux d'origine si elle est nouvelle."""
        mine = {k: getattr(self, k) for k in PER_CAMERA}
        if not name or name == self.camera_name or not self.camera_name and index == self.camera:
            return mine
        fresh = Config()
        return {k: getattr(fresh, k) for k in PER_CAMERA} | (self.cameras.get(name) or self.cameras.get(f"n° {index}") or {})

    def use_camera(self, name, index):
        """Range les réglages de la caméra précédente et reprend ceux de celle-ci. Un réglage d'avant les noms suit le numéro."""
        if name == self.camera_name:
            return
        if self.camera_name or index != self.camera:
            own = self.settings_of(name, index)
            self.cameras[self.camera_name or f"n° {self.camera}"] = {k: getattr(self, k) for k in PER_CAMERA}
            for k, v in own.items():
                setattr(self, k, v)
            self.cameras.pop(name, None) or self.cameras.pop(f"n° {index}", None)
        self.camera_name = name
        self.use_screen(self.shown_on)

    def use_screen(self, name, first=""):
        """Range les calibrations de l'écran précédent et reprend celles de celui-ci. Vrai si elles ont changé.
        Une calibration d'avant les noms d'écran revient à « first », sinon à celui-ci."""
        self.shown_on = name
        if not name:
            return False
        if not self.screen:
            self.screen = first or name
            for c in self.cameras.values():
                c["screen"] = c.get("screen") or self.screen
        if name == self.screen:
            return False
        self.screens[self.screen] = self.calibrations
        self.calibrations = self.screens.pop(name, {})
        self.screen = name
        return True

    def fit(self, width, height):
        """Taille réelle de l'image. Entre portrait et paysage, la focale reste la même : le champ horizontal, non."""
        if (width > height) != (self.width > self.height):
            self.hfov_deg = 2 * math.degrees(math.atan(math.tan(math.radians(self.hfov_deg) / 2) * self.height / self.width))
        self.width, self.height = width, height

    def turn(self, degrees):
        """Tourne l'image. Les calibrations tournent avec elle et restent justes, si la caméra n'a pas bougé."""
        by = (degrees - self.rotation) % 360
        self.rotation = degrees
        if by % 180:
            self.fit(self.height, self.width)
        for c in (c for of in (self.calibrations, *self.screens.values()) for c in of.values()):
            pose = Pose.from_rvec(c["rvec"], c["t"]) @ Pose.from_rvec([0, 0, -math.radians(by)], np.zeros(3))
            c["rvec"] = pose.rvec.tolist()

    @staticmethod
    def load(path=DEFAULT):
        p = Path(path)
        d = json.loads(p.read_text()) if p.exists() else {}
        d["clicks"] = {clean(k): v for k, v in d.get("clicks", {}).items()}
        return Config(**{k: v for k, v in d.items() if k in Config.__dataclass_fields__})

    def save(self, path=DEFAULT):
        Path(path).write_text(json.dumps(asdict(self), indent=1))
