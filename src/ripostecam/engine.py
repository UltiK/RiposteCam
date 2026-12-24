"""Cœur du suivi, indépendant de la caméra, du micro et du jeu : mêmes calculs en direct et en relecture."""
import time
from collections import deque
from dataclasses import asdict

import cv2
import numpy as np

from .aim import AimHistory
from .calibration import MIN_SHOTS, Calibration, default_calibration, solve
from .geometry import Camera
from .marker import MarkerTracker
from .motion import Motion
from .photo import MODEL, PhotoTracker
from .reload import ReloadWatch
from .trigger import ClickModel, pick_shots

LEARN_SHOTS = 5       # les tirs sur cibles complètent ensuite l'apprentissage
LEANT = 0.15          # m : décalage de l'arme qui prouve qu'on s'est penché ; mesuré sur le tireur, 22 à 37 cm
PHOTO_MAX_ERROR = 0.05   # m, au-delà le mode photo ferait sauter la visée au lieu de la secourir
BANG_GUARD = 0.2      # s, durée pendant laquelle une détonation jouée par le stand peut tromper le micro
BANG_LATE = 0.03      # s, retard possible de cette annonce
CASE_GUARD = 0.45     # s, tintement de la douille jouée par le stand
AIMED = 0.30, 0.30    # s depuis la dernière image où l'arme vise l'écran, et part de l'écran tolérée autour de lui
NEXT_TARGET = 0.8     # s, délai minimal entre deux cibles de calibration
SHOT_WAIT = 0.12     # attente maximale d'une image postérieure au tir
AHEAD = 0.020        # s, une image prise si peu avant le tir suffit (1,3 mm d'écart en visée, 4 mm en mouvement)


class Engine:
    def __init__(self, cfg, send=lambda m: None, camera=None, photo=True):
        self.cfg, self.send = cfg, send
        self.trackers = {"marqueurs": None}
        if photo and MODEL.exists():
            self.trackers["photo"] = None
        self.motion = Motion()       # netteté en mouvement, mesurée seulement si un écran de débogage est ouvert
        self.watched = False
        self.use_camera(camera)
        self.on_click_model = lambda model: None
        self.use_mic("")
        self._bang = self._bang_end = self._case = -1e9       # sons joués par les haut-parleurs du stand
        self._aimed = -1e9           # dernière image où l'arme vise l'écran, ou presque
        self._seen_until = -1e9      # heure de la dernière image traitée, arme visible ou non
        self.magazine = ReloadWatch()
        self.shoulders = 0.0         # inclinaison des épaules, en degrés ; voir BodyTracker
        self.leaning_out = False     # le jeu suit la tête du tireur : chaque image compte
        self._shots = deque()
        self._target = None          # cible de calibration en cours
        self._leant = False          # au moins une cible demandée penché
        self._side = 0               # à tirer penché : -1 à gauche, 1 à droite
        self._upright = {}           # {suivi: [abscisses de l'arme, tirs droits]}
        self._samples = None         # {suivi: ([poses], [cibles])}
        self._validated = -1e9       # heure du dernier tir retenu pour la calibration
        self._learning = None        # bruits entendus pendant l'apprentissage
        self._lesson = []            # les mêmes, puis les tirs sur cibles

    def use_camera(self, camera=None):
        """Repart sur la caméra que décrit cfg, avec ses calibrations. La forme mesurée de la planche reste."""
        cfg = self.cfg
        self.camera = camera or Camera.from_fov(cfg.width, cfg.height, cfg.hfov_deg)
        old = self.trackers["marqueurs"]
        self.trackers["marqueurs"] = MarkerTracker(self.camera, *(old.shape if old else (cfg.fold_deg, cfg.fold_margin_mm)))
        if "photo" in self.trackers:
            if self.trackers["photo"]:
                self.trackers["photo"].use(self.camera)
            else:
                self.trackers["photo"] = PhotoTracker(self.camera)
        self.cal = {}
        for name in self.trackers:
            d = cfg.calibrations.get(name)
            self.cal[name] = Calibration.from_dict(d) if d else default_calibration(cfg.screen_h_m)
        self.motion.clear()
        self.aim = AimHistory()
        self.poses = {n: deque(maxlen=90) for n in self.trackers}
        self.seen = {n: False for n in self.trackers}
        self.source = None
        self._samples = self._target = None

    # --- images -----------------------------------------------------------------
    def frame(self, bgr, t, hint=None):
        gray = cv2.cvtColor(bgr, cv2.COLOR_BGR2GRAY)
        for name, tr in self.trackers.items():
            if not self._needed(name):
                self.seen[name] = False
                continue
            pose = tr.track(gray) if name == "marqueurs" else tr.track(bgr, hint)
            self.seen[name] = pose is not None
            if name == "marqueurs" and self.watched:
                self.motion.image(t, gray, tr.found, pose is not None)
            if name == "marqueurs" and self.magazine.image(t, tr.found, self.shoulders):
                self._reloaded(t)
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
                near = max(abs(xy[0]) / self.cfg.screen_w_m, abs(xy[1]) / self.cfg.screen_h_m) < 0.5 + AIMED[1]
                if self._samples is not None or src not in self.cfg.calibrations:      # non calibrée : on ignore où elle vise
                    near = True
                if near and self._in_view(t):
                    self._aimed = t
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

    def _in_view(self, t):
        """Arme à l'image juste avant t. Le suivi photo la voit parfois où elle n'est pas : il ne compte qu'en l'absence de marqueurs."""
        poses = self.poses["marqueurs"]
        if self.cfg.mode == "photo" or not poses and "marqueurs" not in self.cfg.calibrations:
            poses = self.poses.get("photo", ())
        return bool(poses) and poses[-1][0] > t - AIMED[0]

    def view(self):
        """Ce que le suivi tire de la dernière image, pour l'écran de débogage ; points en parts de l'image."""
        size = np.array(self.camera.size, float)
        part = lambda pts: np.round(np.asarray(pts) / size, 4).tolist()
        found = self.trackers["marqueurs"].found if self._needed("marqueurs") else {}
        m = {"tags": {str(i): part(q) for i, q in found.items()}, "seen": self.seen, "source": "", "shoulders": round(self.shoulders, 1),
             "motion": self.motion.report()}
        src = self.source
        if src and self.seen[src]:
            pose, cal = self.poses[src][-1][1], self.cal[src]
            m["source"] = src
            ends = pose.apply([[0, 0, 0], [0.25 * np.tan(cal.bore[0]), 0.25 * np.tan(cal.bore[1]), 0.25]])
            if ends[:, 2].min() > 0.05:
                m["barrel"] = part(self.camera.project(ends))
            w = cal.camera_in_screen @ pose
            m["place"] = [round(100 * float(v), 1) for v in (w.t[0], -w.t[1], -w.t[2])]      # cm : à droite, au-dessus du centre, recul
            m["roll"] = round(float(np.degrees(np.arctan2(w.R[1, 0], w.R[0, 0]))), 1)        # degrés, positif vers la droite
        return m

    # --- tir --------------------------------------------------------------------
    def use_mic(self, name):
        """Le même tir ne sonne pas pareil dans deux micros : chacun a son apprentissage."""
        self.mic = name
        self.click = ClickModel(**self.cfg.clicks.get(name, {}))

    def listening(self, t):
        """Ce que le micro doit prendre pour un tir à l'instant t (voir ClickDetector). Appelé depuis le fil audio."""
        if self._stand_heard(t):
            return "rien"
        if self._learning is not None:
            return "tout"
        if self.magazine.leaning(t):
            return "rien"
        if self._samples is None:
            if self.cfg.sensitivity == "basse" or self._case - BANG_LATE <= t < self._case + CASE_GUARD:
                return "net"
            if self.cfg.sensitivity == "haute":
                return "large"
        return "tout" if t - self._aimed < AIMED[0] else "strict"

    def _stand_heard(self, t):
        """Détonation du stand dans les haut-parleurs à l'instant t."""
        return self._bang - BANG_LATE <= t < self._bang_end

    def shot(self, t):
        """Tir reconnu. Appelé depuis le fil audio : le stand tonne aussitôt, l'impact suit dès que la visée est connue."""
        if self._learning is not None:
            return
        if self._samples is None:
            self.send({"type": "bang", "age": round(time.monotonic() - t, 4)})
        self._shots.append(t)

    def sound(self, c):
        """Bruit sec, tir ou non (voir trigger.Click)."""
        if self._learning is not None:
            if not self._in_view(c.t):      # on prend l'arme en main, ou on touche au clavier
                return
            self._learning.append(c)
            count = len(pick_shots(self._learning))
            self.send({"type": "learn", "count": count, "total": LEARN_SHOTS})
            if count >= LEARN_SHOTS:
                self._lesson, self._learning = self._learning, None
                self.set_click(ClickModel.learn(self._lesson))
                self.send({"type": "learn_done"})
            return
        if self._samples is not None and c.verdict in ("tir", "trop fort"):      # les tirs sur cibles complètent l'apprentissage
            self._lesson.append(c)
            self.set_click(ClickModel.learn(self._lesson))
        if self.magazine.leaning(c.t) and not self._stand_heard(c.t):
            if self.click.shape and self.magazine.sound(c.t, c.level - self.click.level):
                self._reloaded(c.t)
            if c.verdict == "son du stand":
                c.verdict = "arme penchée"
        if c.verdict != "tir" and self.click.shape and c.level > self.click.level - 20:      # plus faible : armement ou retour de détente
            self.send({"type": "noise", "why": c.verdict, "gap": round(c.level - self.click.level)})

    def stance(self, t, s):
        """Position du corps sur l'image de l'instant t (voir BodyTracker). Appelé depuis le fil du corps."""
        self.shoulders = s[2] if s else 0.0
        if self.leaning_out:
            m = {"type": "head", "seen": s is not None, "age": round(time.monotonic() - t, 4)}
            if s:
                m["x"], m["width"], m["y"], m["face"] = (round(s[i], 5) for i in (0, 1, 3, 4))
            self.send(m)

    def _reloaded(self, t):
        self.send({"type": "reload", "age": round(time.monotonic() - t, 4)})

    def set_click(self, model):
        self.click = model
        self.cfg.clicks[self.mic] = asdict(model)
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
        m = {"type": "aim", "valid": xy is not None, "source": self.source or "", "leaning": self.magazine.leaning(now)}
        if xy is not None:
            m["x"], m["y"] = self.norm(xy)
        return m

    # --- calibration ------------------------------------------------------------
    def _calibration_shot(self, t):
        if self._target is None or t - self._validated < NEXT_TARGET:
            return
        used, straight = [], False
        for name, poses in self.poses.items():
            near = [p for tp, p in poses if abs(tp - t) < 0.06]
            if not near:
                continue
            pose, rest = near[len(near) // 2], self._upright.setdefault(name, [])
            if not self._side:
                rest.append(pose.t[0])
            elif rest and self._side * (np.median(rest) - pose.t[0]) < LEANT:      # la caméra voit la gauche du tireur à droite
                straight = True
                continue
            self._samples[name][0].append(pose)
            self._samples[name][1].append(self._target)
            used.append(name)
        if used:
            self._validated = t
        self.send({"type": "calib_shot", "valid": bool(used), "seen": used, "straight": straight and not used})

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
        elif cmd == "sensitivity" and m["value"] in ("basse", "normale", "haute"):
            self.cfg.sensitivity = m["value"]
        elif cmd == "bang":      # détonation, ou instructeur qui parle : durée dans « for »
            self._bang = time.monotonic()
            self._bang_end = max(self._bang_end, self._bang + (m.get("for") or BANG_GUARD))
        elif cmd == "case":
            self._case = time.monotonic()
        elif cmd == "lean":
            self.leaning_out = bool(m["on"])
        elif cmd == "motion":      # nouveau bilan de netteté
            self.motion.clear()
        elif cmd == "learn":
            self._learning = []
            self.send({"type": "learn", "count": 0, "total": LEARN_SHOTS})
        elif cmd == "calib_start":
            self._samples, self._target, self._upright = {n: ([], []) for n in self.trackers}, None, {}
            self._leant = False
        elif cmd == "calib_target":
            self._target = np.array([(m["x"] - 0.5) * self.cfg.screen_w_m, (m["y"] - 0.5) * self.cfg.screen_h_m])
            self._side = int(m.get("side", 0))
            self._leant = self._leant or self._side != 0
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
                self.cfg.calibrations[name] = c.to_dict() | {"leant": self._leant}
                res[name] = {"error_cm": round(100 * c.loo_m, 2), "shots": len(poses), "rejected": len(c.rejected)}
        self._samples = self._target = None
        self._shots.clear()
        self.aim = AimHistory()
        self.send({"type": "calib_done", "ok": bool(res), "result": res})
