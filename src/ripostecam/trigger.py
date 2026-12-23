"""Détection du tir à sec par le claquement du chien.

Une pression s'entend en deux temps : le déclic de la gâchette, puis le chien, environ 15 ms plus tard et 25 dB plus fort.
Le tir est annoncé 4 ms après ce claquement, s'il réunit trois conditions :
1. niveau : au moins celui appris sur vos propres tirs à sec, qui écarte l'armement et le retour de détente ;
2. contraste : il jaillit nettement au-dessus des instants qui le précèdent ;
3. forme : son spectre ressemble à celui de vos tirs.
"""
import re
import threading
import time
from dataclasses import dataclass, field

import numpy as np
from scipy.signal import butter, sosfilt

RATE = 48000
HOP = 96                  # 2 ms
WINDOW = 1440             # 30 ms : un déclic et le claquement qui le suit forment un seul événement
REFRACTORY = 0.15         # s, deux tirs ne peuvent être plus proches
N_BANDS = 24
CONTRAST = 14.0           # dB au-dessus des 4 à 16 ms précédentes ; 21 à 31 sur de vrais tirs
SIMILARITY = 0.80         # 0,86 à 0,99 sur de vrais tirs absents du modèle ; 9 bruits aussi forts sur 10 sont en dessous
NEIGHBOUR = 0.55          # s, un claquement plus faible à moins de cela du tir fait partie de la même pression
_EDGES = np.geomspace(1000, 20000, N_BANDS + 1)
_BINS = [slice(*np.searchsorted(np.fft.rfftfreq(2048, 1 / RATE), e)) for e in zip(_EDGES, _EDGES[1:])]


def _unit(v):
    v = np.asarray(v, float) - np.mean(v)
    return v / (np.linalg.norm(v) + 1e-9)


def signature(x):
    """Forme du spectre, indépendante du volume."""
    spec = np.abs(np.fft.rfft(x * np.hanning(len(x)), 2048)) ** 2
    return _unit([np.log(spec[b].mean() + 1e-12) for b in _BINS])


def level(x):
    return 10 * np.log10(float(np.mean(x ** 2)) + 1e-12)


def pick_shots(events):
    """Parmi des événements d'apprentissage, garde le claquement principal de chaque pression."""
    tops = [e for e in events if all(e[5] >= o[5] for o in events if abs(o[0] - e[0]) < NEIGHBOUR)]
    if not tops:
        return []
    # Pression lente : l'armement est isolé, donc retenu lui aussi. Le quartile haut reste au niveau des vrais tirs.
    ref = np.percentile([e[5] for e in tops], 75)
    return [e for e in tops if abs(e[5] - ref) < 10]


@dataclass
class ClickModel:
    template: list = field(default_factory=list)
    min_similarity: float = SIMILARITY
    min_ratio: float = 12.0
    min_level: float = -200.0     # dB, sous ce niveau ce n'est pas la chute du chien

    def __post_init__(self):
        if len(self.template) == 3 * N_BANDS:      # ancien réglage, sur trois tranches de 10 ms : la plus forte contient le choc
            parts = np.reshape(self.template, (3, N_BANDS))
            self.template, self.min_similarity = _unit(parts[parts.mean(1).argmax()]).tolist(), SIMILARITY

    @staticmethod
    def learn(signatures):
        S = np.array(signatures)
        # Ressemblance de chaque tir avec la moyenne des autres : plus vos tirs se répètent, plus le tri est sévère.
        r = np.array([s @ _unit(S.sum(0) - s) for s in S]) if len(S) > 1 else np.array([SIMILARITY])
        return ClickModel(_unit(S.mean(0)).tolist(), float(np.clip(min(r.mean() - 3.5 * r.std(), r.min() - 0.05), 0.5, 0.85)))

    @staticmethod
    def from_events(events):
        shots = pick_shots(events)
        model = ClickModel.learn([e[2] for e in shots])
        low = min(e[5] for e in shots)
        weaker = [e[5] for e in events if e[5] < low]
        model.min_level = float(max([low - 10] + [(low + w) / 2 for w in weaker]))
        return model

    def score(self, sig):
        return float(np.dot(self.template, sig)) if self.template else 1.0


class ClickDetector:
    """Traite un flux audio par blocs.

    on_shot(heure) est appelé dès qu'un tir est reconnu, 4 ms après le claquement. feed() renvoie en plus tous les bruits
    secs, 30 ms après leur début, pour l'apprentissage : (heure, ratio, signature, similarité, tir, niveau).
    """

    def __init__(self, model=None, on_shot=lambda t: None):
        self.model = model or ClickModel()
        self.on_shot = on_shot
        self._sos = butter(4, 1500, "high", fs=RATE, output="sos")
        self._zi = np.zeros((self._sos.shape[0], 2))
        self._last = -np.inf     # heure du dernier tir
        self._heard = -np.inf, 0.0      # dernier bruit sec : heure, niveau
        self._reset(None)

    def _reset(self, t0):
        self._buf, self._t0 = np.zeros(0), t0      # _t0 : heure de _buf[0]
        self._pos = self._watch = 0                # premiers échantillons non analysés, par chaque lecture
        self._start = self._noise = None           # début du bruit en cours, plancher de bruit

    def feed(self, block, t_start):
        x, self._zi = sosfilt(self._sos, np.asarray(block, float), zi=self._zi)
        if self._t0 is None or abs(self._t0 + len(self._buf) / RATE - t_start) > 0.05:
            self._reset(t_start)
        self._buf = np.concatenate([self._buf, x])
        if self.model.template:
            self._find_shots()
        events = self._find_events()
        drop = max(0, min(self._pos, self._watch if self.model.template else self._pos) - RATE // 10)
        self._buf, self._t0 = self._buf[drop:], self._t0 + drop / RATE
        self._pos, self._watch = self._pos - drop, max(self._watch - drop, 0)
        self._start = None if self._start is None else self._start - drop
        return events

    def _impact(self, i):
        """Front du choc autour de la tranche i, et forme de son spectre ; None s'il manque des échantillons."""
        if i + 2 * HOP > len(self._buf):
            return None
        i = max(i - HOP, 0)                 # il a pu commencer à la fin de la tranche précédente
        w = np.abs(self._buf[i:i + 3 * HOP])
        i += int(np.argmax(w > 0.4 * w.max()))
        if i + 2 * HOP > len(self._buf):
            return None
        return i, signature(self._buf[max(i - HOP, 0):i + 2 * HOP])

    def _find_shots(self):
        while self._watch + HOP <= len(self._buf):
            i = self._watch
            here = level(self._buf[i:i + HOP])
            if here >= self.model.min_level and self._t0 + i / RATE - self._last > REFRACTORY:
                before = self._buf[max(i - 8 * HOP, 0):max(i - 2 * HOP, 0)]
                if len(before) and here - level(before) >= CONTRAST:
                    hit = self._impact(i)
                    if hit is None:
                        return
                    if self.model.score(hit[1]) >= self.model.min_similarity:
                        self._last = self._t0 + hit[0] / RATE
                        self.on_shot(self._last)
            self._watch += HOP

    def _find_events(self):
        events = []
        while True:
            if self._start is not None:
                if self._start + WINDOW + 3 * HOP > len(self._buf):    # le front peut déborder de la fenêtre
                    return events
                seg = self._buf[self._start:self._start + WINDOW]
                levels = [level(h) for h in seg.reshape(-1, HOP)]
                i, sig = self._impact(self._start + int(np.argmax(levels)) * HOP)
                t = self._t0 + i / RATE
                if t - self._heard[0] > REFRACTORY or max(levels) > self._heard[1]:      # sinon, c'est la résonance du précédent
                    self._heard = t, max(levels)
                    ok = not self.model.template or abs(t - self._last) < WINDOW / RATE
                    events.append((t, self._ratio, sig, self.model.score(sig), ok, max(levels)))
                self._pos, self._start = self._start + WINDOW, None
            if self._pos + HOP > len(self._buf):
                return events
            hop = self._buf[self._pos:self._pos + HOP]
            e = float(np.mean(hop ** 2)) + 1e-12
            if self._noise is None:
                self._noise = e
            if e > self._noise * self.model.min_ratio and e > 1e-8:
                self._start, self._ratio = self._pos, e / self._noise
                continue
            # Le plancher de bruit descend vite et monte lentement.
            self._noise += (0.2 if e < self._noise else 0.01) * (e - self._noise)
            self._pos += HOP


WIRELESS = re.compile(r"airpods|buds|beats|bluetooth|sans fil|wireless|bose|jabra|\bw[hf]-", re.I)
BUILT_IN = re.compile(r"macbook|imac|built.?in|int[ée]gr[ée]|interne|realtek|microphone array", re.I)


def pick_devices(devices, default_in, default_out):
    """Micro à ouvrir et sortie son, d'après la liste de sounddevice.

    Un micro de casque sans fil est écarté s'il y en a un intégré : loin de l'arme, son étouffé, 150 ms de retard.
    """
    mic = devices[default_in] if default_in >= 0 else None
    if mic and (WIRELESS.search(mic["name"]) or mic["default_samplerate"] < 40000):
        mic = next((d for d in devices if d["max_input_channels"] and BUILT_IN.search(d["name"])), mic)
    out = devices[default_out] if default_out >= 0 else None
    return mic, out and {"name": out["name"], "ms": round(1000 * out["default_low_output_latency"]),
                         "wireless": bool(WIRELESS.search(out["name"])) or out["default_low_output_latency"] > 0.06}


def current_devices():
    import sounddevice as sd
    return pick_devices([dict(d, index=i) for i, d in enumerate(sd.query_devices())], *sd.default.device)


class Microphone:
    """Flux micro ; le détecteur annonce les tirs, et on_event(événement) reçoit tous les bruits secs, depuis le fil audio."""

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
