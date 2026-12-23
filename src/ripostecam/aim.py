"""Historique horodaté du point visé : affichage prédit et relecture à l'instant du tir."""
from collections import deque

import numpy as np


class AimHistory:
    def __init__(self, seconds=3.0):
        self.seconds = seconds
        self._s = deque()

    def add(self, t, xy):
        self._s.append((t, float(xy[0]), float(xy[1])))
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

    def predict(self, now, lead=0.0, window=0.10, max_lead=0.08):
        """Point visé estimé pour l'affichage, en compensant le délai de mesure."""
        if now - self.last_time > 0.2:
            return None
        return self._fit(min(now + lead, self.last_time + max_lead), window + max_lead, 0.0)

    def trace(self, t, before=1.0, after=0.2):
        return [(round(s[0] - t, 4), s[1], s[2]) for s in self._s if t - before <= s[0] <= t + after]
