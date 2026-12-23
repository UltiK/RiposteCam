"""Cœur du suivi, indépendant de la caméra, du micro et du jeu : mêmes calculs en direct et en relecture."""
import time
from collections import deque

import cv2
import numpy as np

from .aim import AimHistory
from .calibration import MIN_SHOTS, Calibration, default_calibration, solve
from .geometry import Camera
from .marker import MarkerTracker
from .mount import tags_for
from .photo import MODEL, PhotoTracker
from .trigger import ClickModel, pick_shots

LEARN_SHOTS = 8
PHOTO_MAX_ERROR = 0.05   # m, au-delà le mode photo ferait sauter la visée au lieu de la secourir
BANG_GUARD = 0.2      # s, durée pendant laquelle une détonation jouée par le stand peut tromper le micro
BANG_LATE = 0.03     # s, retard possible de cette annonce, lue entre deux images
SHOT_WAIT = 0.12     # attente maximale d'une image postérieure au tir
AHEAD = 0.020        # s, une image prise si peu avant le tir suffit (1,3 mm d'écart en visée, 4 mm en mouvement)


class Engine:
    def __init__(self, cfg, send=lambda m: None, camera=None, photo=True):
        self.cfg, self.send = cfg, send
        self.camera = camera or Camera.from_fov(cfg.width, cfg.height, cfg.hfov_deg)
        self.trackers = {"marqueurs": MarkerTracker(self.camera, tags_for(cfg.fold_deg, cfg.fold_margin_mm))}
        if photo and MODEL.exists():
            self.trackers["photo"] = PhotoTracker(self.camera)
        self.cal = {}
        for name in self.trackers:
            d = cfg.calibrations.get(name)
            self.cal[name] = Calibration.from_dict(d) if d else default_calibration(cfg.screen_h_m)
        self.click = ClickModel(**cfg.click) if cfg.click else ClickModel()
        self.on_click_model = lambda model: None
        self._bang = -1e9
        self._seen_until = -1e9      # heure de la dernière image traitée, arme visible ou non
        self.aim = AimHistory()
        self.poses = {n: deque(maxlen=90) for n in self.trackers}
        self.seen = {n: False for n in self.trackers}
        self.source = None
        self._shots = deque()
        self._target = None          # cible de calibration en cours
        self._samples = None         # {suivi: ([poses], [cibles])}
        self._learning = None

    # --- images -----------------------------------------------------------------
    def frame(self, bgr, t, hint=None):
        gray = cv2.cvtColor(bgr, cv2.COLOR_BGR2GRAY)
        for name, tr in self.trackers.items():
            if not self._needed(name):
                self.seen[name] = False
                continue
            pose = tr.track(gray) if name == "marqueurs" else tr.track(bgr, hint)
            self.seen[name] = pose is not None
            if pose is not None:
                self.poses[name].append((t, pose))
        src = next((n for n in ("marqueurs", "photo") if self.seen.get(n) and self._allowed(n)), None)
        if src != self.source and src is not None and self.source is not None:
            self.aim = AimHistory()  # ne pas mélanger deux suivis dans un même lissage
        self.source = src or self.source
        if src:
            xy = self.cal[src].aim(self.poses[src][-1][1])
            if xy is not None:
                self.aim.add(t, xy)
        self._seen_until = t
        return src

    def _allowed(self, name):
        """En automatique, la photo ne prend le relais que si sa calibration est bonne."""
        if self.cfg.mode != "auto" or name == "marqueurs" or "marqueurs" not in self.cfg.calibrations:
            return self.cfg.mode in (name, "auto")
        c = self.cfg.calibrations.get(name)
        return c is not None and c["loo_m"] <= PHOTO_MAX_ERROR

    def _needed(self, name):
        if self._samples is not None or self.cfg.mode == name:
            return True
        if self.cfg.mode != "auto":
            return False
        return name == "marqueurs" or (self._allowed(name) and not self.seen["marqueurs"])

    # --- tir --------------------------------------------------------------------
    def shot(self, t):
        """Tir reconnu. Appelé depuis le fil audio : le stand tonne aussitôt, l'impact suit dès que la visée est connue."""
        if self._learning is not None or self._echo(t):
            return
        if self._samples is None:
            self.send({"type": "bang", "age": round(time.monotonic() - t, 4)})
        self._shots.append(t)

    def _echo(self, t):
        """Détonation jouée par le stand, reprise par le micro. L'annonce du stand peut être lue un peu après le son."""
        return self._bang - BANG_LATE <= t < self._bang + BANG_GUARD

    def sound(self, event):
        """Bruit sec, tir ou non : (heure, ratio, signature, similarité, tir, niveau)."""
        t, _, _, sim, ok, _ = event
        if self._echo(t):
            return
        if self._learning is not None:
            self._learning.append(event)
            count = len(pick_shots(self._learning))
            self.send({"type": "learn", "count": count, "total": LEARN_SHOTS})
            if count >= LEARN_SHOTS:
                self.set_click(ClickModel.from_events(self._learning))
                self._learning = None
                self.send({"type": "learn_done"})
        elif not self.click.template:      # son du tir pas encore appris : tout bruit sec compte
            self.shot(t)
        elif not ok:
            self.send({"type": "noise", "similarity": round(sim, 2)})

    def set_click(self, model):
        self.click = model
        self.cfg.click = {"template": model.template, "min_similarity": model.min_similarity, "min_ratio": model.min_ratio,
                          "min_level": model.min_level}
        self.on_click_model(model)

    def flush_shots(self, now):
        """Résout les tirs dont l'image correspondante est arrivée. Renvoie les messages envoyés."""
        out = []
        while self._shots and (self._seen_until >= self._shots[0] - AHEAD or now - self._shots[0] > SHOT_WAIT):
            t = self._shots.popleft()
            if self._samples is not None:
                self._calibration_shot(t)
                continue
            xy = self.aim.at(t) if abs(self.aim.last_time - t) < 0.15 or self.aim.last_time > t else None
            m = {"type": "shot", "age": round(now - t, 4), "valid": xy is not None}
            if xy is not None:
                m["x"], m["y"] = self.norm(xy)
                m["trace"] = [[dt, *self.norm((x, y))] for dt, x, y in self.aim.trace(t)]
            self.send(m)
            out.append(m)
        return out

    def norm(self, xy):
        return [round(float(xy[0]) / self.cfg.screen_w_m + 0.5, 5), round(float(xy[1]) / self.cfg.screen_h_m + 0.5, 5)]

    def aim_message(self, now):
        xy = self.aim.predict(now, self.cfg.display_delay_ms / 1000)
        m = {"type": "aim", "valid": xy is not None, "source": self.source or ""}
        if xy is not None:
            m["x"], m["y"] = self.norm(xy)
        return m

    # --- calibration ------------------------------------------------------------
    def _calibration_shot(self, t):
        if self._target is None:
            return
        used = []
        for name, poses in self.poses.items():
            near = [p for tp, p in poses if abs(tp - t) < 0.06]
            if near:
                self._samples[name][0].append(near[len(near) // 2])
                self._samples[name][1].append(self._target)
                used.append(name)
        self.send({"type": "calib_shot", "valid": bool(used), "seen": used})

    def command(self, m):
        cmd = m.get("cmd")
        if cmd == "screen":
            self.cfg.screen_w_m, self.cfg.screen_h_m = float(m["w"]), float(m["h"])
            for n in self.trackers:
                if n not in self.cfg.calibrations:
                    self.cal[n] = default_calibration(self.cfg.screen_h_m)
        elif cmd == "mode" and m["value"] in ("marqueurs", "photo", "auto"):
            self.cfg.mode = m["value"]
            self.aim = AimHistory()
        elif cmd == "bang":
            self._bang = time.monotonic()
        elif cmd == "learn":
            self._learning = []
        elif cmd == "calib_start":
            self._samples, self._target = {n: ([], []) for n in self.trackers}, None
        elif cmd == "calib_target":
            self._target = np.array([(m["x"] - 0.5) * self.cfg.screen_w_m, (m["y"] - 0.5) * self.cfg.screen_h_m])
        elif cmd == "calib_cancel":
            self._samples = self._target = self._learning = None
        elif cmd == "calib_finish" and self._samples is not None:
            self._finish_calibration()

    def _finish_calibration(self):
        res = {}
        for name, (poses, targets) in self._samples.items():
            if len(poses) >= MIN_SHOTS:
                c = solve(poses, targets, default_calibration(self.cfg.screen_h_m))
                self.cal[name] = c
                self.cfg.calibrations[name] = c.to_dict()
                res[name] = {"error_cm": round(100 * c.loo_m, 2), "shots": len(poses), "rejected": len(c.rejected)}
        self._samples = self._target = None
        self.aim = AimHistory()
        self.send({"type": "calib_done", "ok": bool(res), "result": res})
