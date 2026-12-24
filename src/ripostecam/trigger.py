"""Détection du tir à sec par le claquement du chien.

Une pression s'entend en deux temps : le déclic de la gâchette, puis le chien, environ 15 ms plus tard et 25 dB plus fort.
Chaque bruit sec est comparé à vos propres tirs, appris pendant la calibration, sur son niveau, son attaque et son timbre :
- s'il est net sur les trois, le tir est annoncé 4 ms après le choc ;
- s'il est seulement plausible (tireur plus loin, arme tournée), on attend 34 ms de vérifier qu'il s'éteint comme un choc :
  une voix ou un frottement durent ;
- quand un tir est peu probable (arme hors de vue, douille du stand qui tinte), seul un bruit net compte.
"""
import re
import threading
import time
from dataclasses import dataclass, field

import numpy as np
from scipy.signal import butter, sosfilt

from .devices import clean, microphones

RATE = 48000
HOP = 96                  # 2 ms
BODY = 3 * HOP            # 6 ms : durée du choc lui-même
TAIL = 17 * HOP           # 34 ms : à ce moment, un choc s'est éteint
SHORT = 4.0               # dB perdus à ce moment, au moins ; 5 à 22 sur de vrais tirs, moins de 3 sur une voix
REFRACTORY = 0.15         # s, deux tirs ne peuvent être plus proches
REBOUND = 0.6             # s, après un tir : retour de détente, douille ; un autre tir y est presque aussi fort que le premier
WEAKER = 8.0              # dB, ce « presque »
NEIGHBOUR = 0.55          # s, un bruit nettement plus faible si près du tir fait partie de la même pression
QUIET = -60.0             # dB, rien d'utile en dessous
ONSET = 10.0              # dB au-dessus des 2 à 16 ms précédentes : ce qui fait un bruit sec
LOUDER = 6.0              # dB, écart qui distingue deux chocs rapprochés
# Écart de niveau avec vos tirs (dB), attaque (dB) et ressemblance demandés à un bruit net.
CLEAR, STRICT = (-8.0, 14.0, 0.75), (-8.0, 14.0, 0.85)
# Écart de niveau et ressemblance d'un bruit plausible, selon ce que le contexte autorise.
PLAUSIBLE = {"tout": (-16.0, 0.50), "large": (-22.0, 0.35)}
TOO_LOUD = 12.0
N_BANDS = 24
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


@dataclass
class Click:
    """Un bruit sec."""
    t: float                  # heure du choc
    level: float              # dB, sur ses 2 ms les plus fortes
    contrast: float = 99.0    # dB au-dessus des instants qui le précèdent
    shape: np.ndarray = None  # timbre
    decay: float = 0.0        # dB perdus 16 à 32 ms plus tard
    likeness: float = 1.0     # ressemblance avec vos tirs
    verdict: str = "tir"      # « tir », ou la raison du refus


def pick_shots(clicks):
    """Parmi les bruits de l'apprentissage, le claquement principal de chaque pression."""
    tops = [c for c in clicks if all(c.level > o.level - LOUDER for o in clicks if abs(o.t - c.t) < NEIGHBOUR)]
    if not tops:
        return []
    # Pression lente : l'armement est isolé, donc retenu lui aussi. Le quartile haut reste au niveau des vrais tirs.
    ref = np.percentile([c.level for c in tops], 75)
    return [c for c in tops if abs(c.level - ref) < 10]


@dataclass
class ClickModel:
    """Vos tirs, tels que ce micro les entend."""
    shape: list = field(default_factory=list)
    level: float = 0.0
    cocking: float = -200.0       # dB, bruit le plus fort que fait la détente avant de lâcher le chien

    @staticmethod
    def learn(clicks):
        shots = pick_shots(clicks)
        mean = _unit(np.sum([c.shape for c in shots], 0))
        shots = [c for c in shots if mean @ c.shape > 0.6] or shots      # un autre bruit a pu se glisser parmi les tirs
        ref = float(np.median([c.level for c in shots]))
        before = [c.level for c in clicks if c.level < ref - LOUDER and any(0.1 < s.t - c.t < NEIGHBOUR for s in shots)]
        return ClickModel(_unit(np.sum([c.shape for c in shots], 0)).tolist(), ref, float(max(before, default=-200.0)))

    def likeness(self, shape):
        return float(np.dot(self.shape, shape)) if self.shape else 1.0

    def judge(self, c, context="tout"):
        """« net », « plausible », ou la raison du refus."""
        if not self.shape:                       # son pas encore appris : tout bruit sec peut être un tir
            return "plausible"
        gap = c.level - self.level
        if gap > TOO_LOUD:
            return "trop fort"
        least = STRICT if context == "strict" else CLEAR
        if gap >= least[0] and c.contrast >= least[1] and c.likeness >= least[2]:
            return "net"
        floor, alike = PLAUSIBLE.get(context, PLAUSIBLE["tout"])
        if context != "large":
            floor = max(floor, min(self.cocking + 5 - self.level, -10))
        if gap < floor:
            return "trop faible"
        return "plausible" if c.likeness >= alike else "autre son"


class ClickDetector:
    """Traite un flux audio par blocs.

    on_shot(heure) est appelé dès qu'un tir est reconnu. feed() renvoie en plus tous les bruits secs, 34 ms après leur début.
    context(heure) dit ce qui compte à cet instant : « large », « tout », « net » (seulement un tir évident), « strict » ou « rien ».
    """

    def __init__(self, model=None, on_shot=lambda t: None, context=lambda t: "tout"):
        self.model = model or ClickModel()
        self.on_shot, self.context = on_shot, context
        self._sos = butter(4, 1500, "high", fs=RATE, output="sos")
        self._zi = np.zeros((self._sos.shape[0], 2))
        self._shot = Click(-np.inf, 0.0)      # dernier tir annoncé
        self._reset(None)

    def _reset(self, t0):
        self._buf, self._t0 = np.zeros(0), t0      # _t0 : heure de _buf[0]
        self._pos = 0                              # premier échantillon non examiné
        self._open = None                          # bruit sec en cours : indice de son front, description

    def feed(self, block, t_start):
        x, self._zi = sosfilt(self._sos, np.asarray(block, float), zi=self._zi)
        if self._t0 is None or abs(self._t0 + len(self._buf) / RATE - t_start) > 0.05:
            self._reset(t_start)
        self._buf = np.concatenate([self._buf, x])
        clicks = []
        while self._advance(clicks):
            pass
        drop = max(0, self._pos - RATE // 10)
        self._buf, self._t0, self._pos = self._buf[drop:], self._t0 + drop / RATE, self._pos - drop
        if self._open:
            self._open = self._open[0] - drop, self._open[1]
        return clicks

    def _advance(self, clicks):
        """Examine la tranche suivante de 2 ms. Renvoie False quand il faut attendre la suite du son."""
        i, b = self._pos, self._buf
        if self._open and i >= self._open[0] + TAIL:
            clicks.append(self._close())
            return True
        if i + HOP > len(b):
            return False
        here = level(b[i:i + HOP])
        if here >= QUIET and i >= HOP and here - level(b[max(i - 8 * HOP, 0):max(i - 2 * HOP, HOP)]) >= ONSET:
            if i + 2 * HOP > len(b):
                return False
            w = np.abs(b[i - HOP:i + 2 * HOP])           # il a pu commencer à la fin de la tranche précédente
            front = i - HOP + int(np.argmax(w > 0.4 * w.max()))
            if front + 2 * HOP > len(b):
                return False
            self._hear(front)
        self._pos += HOP
        return True

    def _hear(self, f):
        b = self._buf
        loud = max(level(b[f:f + HOP]), level(b[f + HOP:f + 2 * HOP]))
        if self._open:
            start, c = self._open
            if f < start + BODY:                         # suite du même choc, dont le plus fort arrive parfois après l'attaque
                if loud > c.level:
                    c.level = loud
                    self._judge(c)
                return
            if loud < c.level + LOUDER:                  # résonance
                return
        shape = signature(b[max(f - HOP, 0):f + 2 * HOP])
        c = Click(self._t0 + f / RATE, loud, loud - level(b[max(f - 8 * HOP, 0):max(f - HOP, 1)]), shape,
                  likeness=self.model.likeness(shape))
        self._open = f, c
        self._judge(c)

    def _judge(self, c):
        since = c.t - self._shot.t
        if since < REFRACTORY or since < NEIGHBOUR and c.level > self._shot.level + 10:
            c.verdict = "tir"      # déjà annoncé ; dans le second cas, c'est l'armement du chien qui avait été pris pour le tir
            if c.level > self._shot.level:
                self._shot = c
        elif since < REBOUND and c.level < self._shot.level - WEAKER:
            c.verdict = "retour de détente"
        else:
            c.verdict = self.model.judge(c, self.context(c.t))
            if c.verdict == "net":
                self._accept(c)

    def _close(self):
        (f, c), self._open = self._open, None
        c.decay = c.level - level(self._buf[f + 8 * HOP:f + 16 * HOP])
        if c.verdict == "plausible":
            if c.decay < SHORT:
                c.verdict = "trop long"
            elif (ctx := self.context(c.t)) in ("net", "strict"):
                c.verdict = "pas assez net" if ctx == "net" else "arme hors de vue"
            else:
                self._accept(c)
        return c

    def _accept(self, c):
        if self.context(c.t) == "rien":
            c.verdict = "son du stand"
            return
        c.verdict, self._shot = "tir", c
        self.on_shot(c.t)


WIRELESS = re.compile(r"airpods|buds|beats|bluetooth|sans fil|wireless|bose|jabra|shokz|openrun|\bw[hf]-", re.I)
BUILT_IN = re.compile(r"macbook|imac|built.?in|int[ée]gr[ée]|interne|realtek|microphone array", re.I)


def pick_devices(devices, default_in, default_out):
    """Micro à ouvrir et sortie son, d'après la liste de sounddevice.

    Un micro de casque sans fil est écarté s'il y en a un intégré : loin de l'arme, son étouffé, 150 ms de retard.
    """
    mic = devices[default_in] if default_in >= 0 else next((d for d in devices if d["max_input_channels"]), None)
    if mic and (WIRELESS.search(mic["name"]) or mic["default_samplerate"] < 40000):
        mic = next((d for d in devices if d["max_input_channels"] and BUILT_IN.search(d["name"])), mic)
    out = devices[default_out] if default_out >= 0 else None
    return mic, out and {"name": out["name"], "ms": round(1000 * out["default_low_output_latency"]),
                         "wireless": bool(WIRELESS.search(out["name"])) or out["default_low_output_latency"] > 0.06}


def current_devices():
    import sounddevice as sd
    return pick_devices([dict(d, index=i) for i, d in enumerate(sd.query_devices())], *sd.default.device)


def choose(cfg):
    """Micro et sortie son du stand. Le micro choisi, par son nom ou son numéro, l'emporte s'il est branché."""
    import sounddevice as sd
    mic, speaker = current_devices()
    if isinstance(cfg.microphone, str):
        mic = next((m for m in microphones() if m["name"] == cfg.microphone), mic)
    elif cfg.microphone is not None:
        mic = dict(sd.query_devices(cfg.microphone), index=cfg.microphone)
    if mic is None:
        raise OSError("aucun micro branché")
    return dict(mic, name=clean(mic["name"])), speaker and dict(speaker, name=clean(speaker["name"]))


def refresh():
    """Relit la liste des appareils de son : elle est figée au premier appel. Aucun flux ne doit être ouvert."""
    import sounddevice as sd
    sd._terminate()
    sd._initialize()


TAPE_MAX = 5 * 60 * RATE // 128      # 5 minutes


class Microphone:
    """Flux micro ; le détecteur annonce les tirs, et on_click(bruit) reçoit tous les bruits secs, depuis le fil audio."""

    def __init__(self, detector, on_click, device=None):
        import sounddevice as sd
        self.detector, self.on_click = detector, on_click
        self.lost = 0             # morceaux de son perdus, faute de temps de calcul
        self.tape = None          # liste de blocs, pendant la calibration
        self.peak = 0.0           # niveau le plus fort depuis la dernière lecture, 1 au plus
        self._lock = threading.Lock()
        self.stream = sd.InputStream(samplerate=RATE, channels=1, blocksize=128, device=device,
                                     latency="low", callback=self._cb)

    def _cb(self, data, frames, info, status):
        # Heure de capture ramenée à l'horloge du reste du programme.
        age = self.stream.time - info.inputBufferAdcTime
        if not 0 <= age < 0.5:
            age = self.stream.latency
        if status and status.input_overflow:
            self.lost += 1
        self.peak = max(self.peak, float(np.abs(data).max()))
        if self.tape is not None and len(self.tape) < TAPE_MAX:
            self.tape.append(data[:, 0].copy())
        with self._lock:
            for c in self.detector.feed(data[:, 0], time.monotonic() - age):
                self.on_click(c)

    def set_model(self, model):
        with self._lock:
            self.detector.model = model

    def start(self):
        self.stream.start()

    def stop(self):
        self.stream.stop()
        self.stream.close()
