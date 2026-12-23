"""Historique horodaté du point visé : affichage prédit et relecture à l'instant du tir."""
from collections import deque

import numpy as np


class Smoother:
    """Filtre adaptatif (« One Euro ») : ferme quand l'arme est immobile, presque transparent quand elle bouge.

    L'extrapolation n'agit qu'en mouvement : arme immobile, elle ne ferait qu'amplifier le bruit.
    Réglé sur une vraie vidéo : tremblement divisé par 3,5, erreur à peu près inchangée à l'arrêt.
    """
    MIN_CUTOFF, SPEED_GAIN = 1.5, 20.0      # Hz, Hz par m/s
    SLOW, FAST = 0.08, 0.28                 # m/s : début et pleine extrapolation

    def __init__(self):
        self.t = None

    def add(self, t, xy):
        z = np.array(xy, float)
        if self.t is None or t - self.t > 0.15:
            self.x, self.v = z.copy(), np.zeros(2)
        elif t <= self.t:
            return
        else:
            dt = t - self.t
            gain = lambda hz: 1 / (1 + 1 / (2 * np.pi * hz * dt))
            self.v = self.v + gain(2.0) * ((z - self.raw) / dt - self.v)
            self.x = self.x + gain(self.MIN_CUTOFF + self.SPEED_GAIN * np.linalg.norm(self.v)) * (z - self.x)
        self.raw, self.t = z, t

    def predict(self, ahead):
        k = np.clip((np.linalg.norm(self.v) - self.SLOW) / (self.FAST - self.SLOW), 0, 1)
        return self.x + self.v * k * ahead


class AimHistory:
    def __init__(self, seconds=3.0):
        self.seconds = seconds
        self._s = deque()
        self._smooth = Smoother()

    def add(self, t, xy):
        self._s.append((t, float(xy[0]), float(xy[1])))
        self._smooth.add(t, xy)
        while self._s and t - self._s[0][0] > self.seconds:
            self._s.popleft()

    @property
    def last_time(self):
        return self._s[-1][0] if self._s else -np.inf

    def _fit(self, t, before, after):
        a = np.array([s for s in self._s if t - before <= s[0] <= t + after])
        if len(a) == 0:
            return None
        if len(a) < 3 or np.ptp(a[:, 0]) < 1e-4:
            return a[np.argmin(abs(a[:, 0] - t)), 1:]
        # Droite locale : lisse le bruit sans introduire de retard sur un mouvement régulier.
        A = np.stack([np.ones(len(a)), a[:, 0] - t], 1)
        return np.linalg.lstsq(A, a[:, 1:], rcond=None)[0][0]

    def at(self, t, window=0.05):
        """Point visé à l'instant t passé."""
        return self._fit(t, window, window)

    def predict(self, now, lead=0.0, max_lead=0.08):
        """Point visé estimé pour l'affichage, en compensant le délai de mesure."""
        if now - self.last_time > 0.2:
            return None
        return self._smooth.predict(float(np.clip(now + lead - self.last_time, 0, max_lead)))

    def trace(self, t, before=1.0, after=0.2):
        return [(round(s[0] - t, 4), s[1], s[2]) for s in self._s if t - before <= s[0] <= t + after]
