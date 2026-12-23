"""Détection du tir à sec par le claquement du chien.

1. attaque : l'énergie au-dessus de 1,5 kHz dépasse nettement le bruit ambiant ;
2. signature : le spectre du bruit est comparé à celui appris sur vos propres tirs à sec.
"""
import threading
import time
from dataclasses import dataclass, field

import numpy as np
from scipy.signal import butter, sosfilt

RATE = 48000
HOP = 96                  # 2 ms
SIG_LEN = 1440            # 30 ms analysées après l'attaque
REFRACTORY = 0.15         # s, deux tirs ne peuvent être plus proches
N_BANDS = 24


def signature(x):
    """Spectre logarithmique normalisé sur 3 tranches temporelles, indépendant du volume."""
    edges = np.geomspace(1000, 20000, N_BANDS + 1)
    out = []
    for part in np.array_split(x, 3):
        spec = np.abs(np.fft.rfft(part * np.hanning(len(part)), 2048)) ** 2
        f = np.fft.rfftfreq(2048, 1 / RATE)
        out.append([np.log(spec[(f >= a) & (f < b)].mean() + 1e-12) for a, b in zip(edges, edges[1:])])
    v = np.array(out).ravel()
    v -= v.mean()
    return v / (np.linalg.norm(v) + 1e-9)


@dataclass
class ClickModel:
    template: list = field(default_factory=list)
    min_similarity: float = 0.0
    min_ratio: float = 12.0

    @staticmethod
    def learn(signatures):
        S = np.array(signatures)
        mean = S.mean(0)
        mean /= np.linalg.norm(mean)
        sims = S @ mean
        return ClickModel(mean.tolist(), float(max(0.3, sims.mean() - 4 * sims.std() - 0.03)))

    def score(self, sig):
        return float(np.dot(self.template, sig)) if self.template else 1.0


class ClickDetector:
    """Traite un flux audio par blocs ; feed() renvoie les événements (t, ratio, signature, similarité, accepté)."""

    def __init__(self, model=None):
        self.model = model or ClickModel()
        self._sos = butter(4, 1500, "high", fs=RATE, output="sos")
        self._zi = np.zeros((self._sos.shape[0], 2))
        self._buf = np.zeros(0)
        self._pos = 0            # premier échantillon non analysé, dans _buf
        self._t0 = None          # heure de _buf[0]
        self._noise = None
        self._last = -np.inf

    def feed(self, block, t_start):
        x, self._zi = sosfilt(self._sos, np.asarray(block, float), zi=self._zi)
        if self._t0 is None or abs(self._t0 + len(self._buf) / RATE - t_start) > 0.05:
            self._buf, self._pos, self._t0 = np.zeros(0), 0, t_start
        self._buf = np.concatenate([self._buf, x])
        events = []
        while self._pos + SIG_LEN + HOP <= len(self._buf):
            hop = self._buf[self._pos:self._pos + HOP]
            e = float(np.mean(hop ** 2)) + 1e-12
            if self._noise is None:
                self._noise = e
            t = self._t0 + self._pos / RATE
            if e > self._noise * self.model.min_ratio and e > 1e-8 and t - self._last > REFRACTORY:
                peak = np.abs(hop)
                on = int(np.argmax(peak > 0.3 * peak.max()))
                seg = self._buf[self._pos + on:self._pos + on + SIG_LEN]
                sig = signature(seg)
                sim = self.model.score(sig)
                ok = sim >= self.model.min_similarity
                events.append((t + on / RATE, e / self._noise, sig, sim, ok))
                if ok:
                    self._last = t
                    self._pos += SIG_LEN
                    continue
                self._pos += HOP * 5
                continue
            # Le plancher de bruit descend vite et monte lentement.
            k = 0.2 if e < self._noise else 0.01
            self._noise += k * (e - self._noise)
            self._pos += HOP
        drop = max(0, self._pos - RATE // 10)
        self._buf, self._pos, self._t0 = self._buf[drop:], self._pos - drop, self._t0 + drop / RATE
        return events


class Microphone:
    """Flux micro ; appelle on_event(événement) depuis le fil audio."""

    def __init__(self, detector, on_event, device=None):
        import sounddevice as sd
        self.detector, self.on_event = detector, on_event
        self._lock = threading.Lock()
        self.stream = sd.InputStream(samplerate=RATE, channels=1, blocksize=128, device=device,
                                     latency="low", callback=self._cb)

    def _cb(self, data, frames, info, status):
        # Heure de capture ramenée à l'horloge du reste du programme.
        age = self.stream.time - info.inputBufferAdcTime
        if not 0 <= age < 0.5:
            age = self.stream.latency
        with self._lock:
            for ev in self.detector.feed(data[:, 0], time.monotonic() - age):
                self.on_event(ev)

    def set_model(self, model):
        with self._lock:
            self.detector.model = model

    def start(self):
        self.stream.start()

    def stop(self):
        self.stream.stop()
        self.stream.close()
