"""Rechargement reconnu à la caméra : pour changer de chargeur, on penche l'arme sur le côté.

En visée, l'arme penche de moins de 20° ; pendant un changement de chargeur, de 45 à 95°, une à trois secondes. L'angle se lit sur un
seul marqueur, sans calibration. Qui se penche derrière un abri incline aussi son arme, jusqu'à 45° : ce que penchent les épaules est
retiré. Le chargeur est remis quand il claque, l'arme encore penchée ; s'il n'a pas claqué, quand elle se redresse.
"""
import numpy as np

LEAN, UPRIGHT = 30.0, 20.0      # degrés : penchée au-delà du premier, redressée en deçà du second
HELD = 0.4            # s, penchée depuis au moins ce temps quand le chargeur claque : le retrait, plus tôt, claque moins fort
ALONE = 0.6           # s, idem quand rien n'a claqué
LOUD = -12.0          # dB par rapport à vos tirs : le chargeur claque presque aussi fort
FRESH = 0.2           # s, un claquement ne compte que si l'arme est encore à l'image : la poser sur la table claque aussi
LOST = 1.0            # s hors de l'image, on ne sait plus ce qu'elle devient
AGAIN = 0.8           # s, plusieurs claquements plus rapprochés sont ceux du même chargeur


def lean(found, shoulders=0.0):
    """Degrés entre l'arme et le buste, d'après les coins lus, {identifiant: 4 points}. shoulders : inclinaison des épaules dans l'image,
    positive si l'épaule gauche est plus basse ; elle ne compte que du côté où l'arme penche."""
    x, y = sum(q[2] + q[3] - q[0] - q[1] for q in found.values())
    angle = -np.degrees(np.arctan2(x, y))
    return abs(angle) - min(max(shoulders * np.sign(angle), 0.0), abs(angle))


class ReloadWatch:
    def __init__(self):
        self._since = None          # depuis quand l'arme est penchée
        self._last = -1e9           # dernière image où elle l'est
        self._heard = -1e9          # dernier claquement de chargeur

    def leaning(self, t):
        """Arme penchée à l'instant t : ce qui claque n'est pas un tir. Appelé aussi depuis le fil audio."""
        return self._since is not None and t - self._last < LOST

    def image(self, t, found, shoulders=0.0):
        """Vrai si l'arme se redresse, chargeur changé sans bruit."""
        if self._since is not None and t - self._last > LOST:
            self._since = None
        if not found:
            return False
        angle = lean(found, shoulders)
        if angle >= LEAN:
            self._since, self._last = self._since if self._since is not None else t, t
        elif angle < UPRIGHT and self._since is not None:
            silent = self._heard < self._since and self._last - self._since >= ALONE
            self._since = None
            return silent
        return False

    def sound(self, t, gap):
        """Vrai si ce bruit sec est celui du chargeur qu'on remet. gap : écart de niveau avec vos tirs, en dB."""
        if self._since is None or gap < LOUD or t - self._since < HELD or t - self._last > FRESH:
            return False
        first, self._heard = t - self._heard > AGAIN, t
        return first
