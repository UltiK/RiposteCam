"""Séance « live » guidée : enregistre vidéo, son et consignes, puis analyse le tout hors ligne."""
import copy
import csv
import json
import threading
import time
import wave
from collections import Counter
from datetime import datetime
from pathlib import Path

import cv2
import numpy as np

from . import trigger
from .body import BodyTracker
from .calibration import default_calibration
from .engine import AIMED, Engine
from .geometry import Camera
from .trigger import RATE, ClickDetector, ClickModel, pick_shots

# (identifiant, durée en s, consigne, cible à viser ou None)
SCRIPT = [
    ("silence", 5, "Arme visée au centre, ne bougez pas, silence", (0.5, 0.5)),
    ("tir", 25, "10 tirs à sec, un toutes les 2 secondes, visez le centre", (0.5, 0.5)),
    ("culasse", 12, "Manipulez la culasse 5 fois, SANS presser la détente", None),
    ("chargeur", 12, "Retirez et remettez le chargeur 3 fois", None),
    ("bruits", 12, "Parlez, tapez dans vos mains, posez un objet. Aucun tir", None),
    ("coins", 6, "Visez le coin haut gauche", (0.08, 0.1)),
    ("coins", 6, "Visez le coin haut droit", (0.92, 0.1)),
    ("coins", 6, "Visez le coin bas droit", (0.92, 0.9)),
    ("coins", 6, "Visez le coin bas gauche", (0.08, 0.9)),
    ("rapide", 12, "Passez vite d'un bord à l'autre de l'écran", None),
    ("sortie", 12, "Baissez l'arme, remettez-la en visée, 4 fois", None),
    ("sans_arme", 6, "Posez l'arme et montrez vos mains vides", None),
]


def open_camera(cfg):
    cap = cv2.VideoCapture(cfg.camera)
    cap.set(cv2.CAP_PROP_FRAME_WIDTH, cfg.width)
    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, cfg.height)
    cap.set(cv2.CAP_PROP_FPS, cfg.fps)
    ok, img = cap.read()
    if not ok:
        raise SystemExit("Caméra inaccessible : autorisez la caméra pour votre terminal dans "
                         "Réglages > Confidentialité et sécurité > Caméra, puis relancez.")
    cfg.width, cfg.height = img.shape[1], img.shape[0]
    return cap


def record(cfg, root="data/seances", script=SCRIPT):
    """Enregistre la séance. Échap arrête, Espace passe à la consigne suivante."""
    import sounddevice as sd
    cap = open_camera(cfg)
    mic, _ = trigger.choose(cfg)      # le même que « jouer »
    print("Micro :", mic["name"])
    out = Path(root) / datetime.now().strftime("%Y%m%d-%H%M%S")
    out.mkdir(parents=True)
    audio, first, frames, steps = [], [None], [], []
    lock = threading.Lock()

    def on_audio(data, n, info, status):
        age = stream.time - info.inputBufferAdcTime
        with lock:
            if first[0] is None:
                first[0] = time.monotonic() - (age if 0 <= age < 0.5 else stream.latency)
            audio.append(data[:, 0].copy())

    stream = sd.InputStream(samplerate=RATE, channels=1, blocksize=256, device=mic["index"], latency="low", callback=on_audio)
    video = cv2.VideoWriter(str(out / "video.mp4"), cv2.VideoWriter_fourcc(*"mp4v"), cfg.fps, (cfg.width, cfg.height))
    pending, done = [], threading.Event()

    def writer():  # l'encodage ne doit pas ralentir la capture
        while not done.is_set() or pending:
            if pending:
                video.write(pending.pop(0))
            else:
                time.sleep(0.002)

    th = threading.Thread(target=writer)
    th.start()
    cv2.namedWindow("live", cv2.WINDOW_NORMAL)
    cv2.setWindowProperty("live", cv2.WND_PROP_FULLSCREEN, cv2.WINDOW_FULLSCREEN)
    try:
        with stream:
            for name, seconds, text, target in script:
                t0 = time.monotonic()
                steps.append({"name": name, "start": t0, "text": text, "target": target})
                key = -1
                while time.monotonic() - t0 < seconds:
                    ok, img = cap.read()
                    if not ok:
                        break
                    frames.append(time.monotonic() - cfg.camera_delay_ms / 1000)
                    pending.append(img)
                    if len(frames) % 2:
                        cv2.imshow("live", _prompt(img, text, target, seconds - (time.monotonic() - t0)))
                        key = cv2.waitKey(1) & 0xFF
                    if key in (27, 32):
                        break
                steps[-1]["end"] = time.monotonic()
                if key == 27:
                    break
    finally:
        done.set()
        th.join()
        video.release()
        cap.release()
        cv2.destroyAllWindows()
    save(out, cfg, frames, steps, np.concatenate(audio) if audio else np.zeros(1), first[0] or 0.0,
         mic["name"])
    return out


def save_sound(path, audio):
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes((np.clip(audio, -1, 1) * 32767).astype("<i2").tobytes())


def save(out, cfg, frames, steps, audio, audio_start, mic=""):
    with open(out / "images.csv", "w", newline="") as f:
        csv.writer(f).writerows([[repr(t)] for t in frames])
    save_sound(out / "son.wav", audio)
    (out / "seance.json").write_text(json.dumps({
        "audio_start": audio_start, "steps": steps, "size": [cfg.width, cfg.height], "hfov_deg": cfg.hfov_deg,
        "screen_m": [cfg.screen_w_m, cfg.screen_h_m], "mic": mic}, indent=1, ensure_ascii=False))


def _text(img, s, xy, scale, color=(255, 255, 255)):
    s = s.translate(str.maketrans("éèêàâîôûùçÉÀ", "eeeaaiouucEA"))  # la police OpenCV n'a pas d'accents
    cv2.putText(img, s, xy, cv2.FONT_HERSHEY_SIMPLEX, scale, color, 2, cv2.LINE_AA)


def _prompt(img, text, target, left):
    v = np.zeros((720, 1280, 3), np.uint8)
    v[500:680, 480:800] = cv2.resize(cv2.flip(img, 1), (320, 180))
    _text(v, text, (60, 460), 0.95)
    _text(v, f"{left:.0f} s   (Espace : suivant, Echap : arreter)", (60, 700), 0.6, (160, 160, 160))
    if target:
        c = int(target[0] * 1280), int(target[1] * 720)
        cv2.circle(v, c, 26, (60, 60, 255), 3)
        cv2.circle(v, c, 5, (60, 60, 255), -1)
    return v


def view2d(points, shots, t, label, sources, size=(960, 540)):
    """Vue 2D : uniquement le point visé par le canon, sa trace et les tirs."""
    v = np.full((size[1], size[0], 3), 24, np.uint8)
    px = lambda p: (int(np.clip(p[0], -0.5, 1.5) * size[0]), int(np.clip(p[1], -0.5, 1.5) * size[1]))
    cv2.line(v, (size[0] // 2, 0), (size[0] // 2, size[1]), (50, 50, 50), 1)
    cv2.line(v, (0, size[1] // 2), (size[0], size[1] // 2), (50, 50, 50), 1)
    colors = {"marqueurs": (90, 220, 90), "photo": (240, 170, 60)}
    y = 60
    for name in sources:
        tr = [p for p in points.get(name, []) if t - 1.0 <= p[0] <= t]
        for a, b in zip(tr, tr[1:]):
            if b[0] - a[0] < 0.1:
                cv2.line(v, px(a[1:]), px(b[1:]), colors[name], 1, cv2.LINE_AA)
        live = bool(tr) and t - tr[-1][0] < 0.1
        if live:
            cv2.circle(v, px(tr[-1][1:]), 7, colors[name], -1, cv2.LINE_AA)
        _text(v, f"{name} : {'suivi' if live else 'PERDU'}", (15, y), 0.55, colors[name])
        y += 24
    for ts, x, yy in shots:
        if ts <= t:
            cv2.circle(v, px((x, yy)), 16 if t - ts < 0.25 else 6, (60, 60, 255), 2, cv2.LINE_AA)
    _text(v, label, (15, 28), 0.65)
    return v


def analyse(folder, cfg=None, video=True, use_body=True):
    """Rejoue une séance dans les deux suivis et le détecteur de tir. Écrit rapport.json et vue2d.mp4."""
    from .config import Config
    folder = Path(folder)
    s = json.loads((folder / "seance.json").read_text())
    times = [float(r[0]) for r in csv.reader(open(folder / "images.csv"))]
    cfg = copy.deepcopy(cfg) if cfg else Config()      # le son appris ici ne remplace pas celui du jeu
    cfg.width, cfg.height = s["size"]
    cfg.screen_w_m, cfg.screen_h_m = s["screen_m"]
    eng = Engine(cfg, camera=Camera.from_fov(*s["size"], s["hfov_deg"]))
    with wave.open(str(folder / "son.wav")) as w:
        audio = np.frombuffer(w.readframes(w.getnframes()), "<i2").astype(float) / 32768
    step_of = lambda t: next((x for x in s["steps"] if x["start"] <= t < x["end"]), None)

    try:
        body = BodyTracker() if use_body else None
    except Exception as e:  # le suivi du corps est facultatif
        print("suivi du corps indisponible :", e)
        body = None
    for c in eng.cal:
        if c not in cfg.calibrations:
            eng.cal[c] = default_calibration(cfg.screen_h_m)
    cap = cv2.VideoCapture(str(folder / "video.mp4"))
    pts = {n: [] for n in eng.trackers}
    count, cost, bodies = {}, {n: [] for n in eng.trackers}, 0
    n = 0
    for n, t in enumerate(times, 1):
        ok, img = cap.read()
        if not ok:
            break
        hint = None
        if body:
            if n % 3 == 1:
                body.process(img)
            bodies += bool(body.points)
            hint = body.hint(s["size"])
        gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
        st = step_of(t)
        for name, tr in eng.trackers.items():
            a = time.perf_counter()
            pose = tr.track(gray) if name == "marqueurs" else tr.track(img, hint)
            cost[name].append(time.perf_counter() - a)
            k = count.setdefault(st["name"] if st else "-", {}).setdefault(name, [0, 0])
            k[1] += 1
            if pose is not None:
                k[0] += 1
                xy = eng.cal[name].aim(pose)
                if xy is not None:
                    pts[name].append((t, *eng.norm(xy)))

    def clicks(model, on_shot=lambda t: None, context=lambda t: "tout"):
        d, heard = ClickDetector(model, on_shot, context), []
        for i in range(0, len(audio) - 255, 256):
            heard += d.feed(audio[i:i + 256], s["audio_start"] + i / RATE)
        return heard

    # Comme en jeu : l'arme est dite « en visée » si une image l'a vue pointer l'écran, ou presque, juste avant.
    aimed = np.array([p[0] for p in pts["marqueurs"] or pts.get("photo", []) if max(abs(p[1] - 0.5), abs(p[2] - 0.5)) < 0.5 + AIMED[1]])
    in_sight = lambda t: "tout" if len(aimed) and np.any((aimed <= t + 0.03) & (aimed > t - AIMED[0])) else "strict"
    heard = [c for c in clicks(ClickModel()) if (x := step_of(c.t)) and x["name"] == "tir"]
    report = {"son": {"micro": s.get("mic", ""), "tirs_reconnus": len(pick_shots(heard))}}
    accepted = []
    if len(pick_shots(heard)) >= 4:
        judged = clicks(ClickModel.learn(heard), accepted.append, in_sight)
        report["son"]["acceptes_par_etape"] = {n: sum(1 for t in accepted if (x := step_of(t)) and x["name"] == n)
                                               for n in dict.fromkeys(x["name"] for x in s["steps"])}
        report["son"]["refuses"] = dict(Counter(c.verdict for c in judged if c.verdict != "tir"))
    report["images"] = n
    report["images_par_s"] = round(1 / float(np.median(np.diff(times))), 1) if len(times) > 2 else None
    report["corps_vu"] = round(bodies / max(n, 1), 3) if body else None
    report["suivi"] = {step: {k: round(a / b, 3) for k, (a, b) in v.items()} for step, v in count.items()}
    report["calcul_ms"] = {k: round(1000 * float(np.median(v)), 1) for k, v in cost.items() if v}
    # Tremblement image à image pendant l'étape immobile, en cm sur l'écran.
    report["bruit_cm"] = {}
    for name, p in pts.items():
        q = np.array([x[1:] for x in p if (st := step_of(x[0])) and st["name"] == "silence"])
        if len(q) > 10:
            d = np.diff(q, axis=0) * [cfg.screen_w_m * 100, cfg.screen_h_m * 100] / np.sqrt(2)
            report["bruit_cm"][name] = round(float(1.4826 * np.median(np.abs(d - np.median(d, 0)))), 2)
    (folder / "rapport.json").write_text(json.dumps(report, indent=1, ensure_ascii=False))
    if video and times:
        src = max(pts, key=lambda k: len(pts[k]))
        P = np.array(pts[src]) if pts[src] else np.zeros((0, 3))
        shots = [(t, *P[np.argmin(abs(P[:, 0] - t)), 1:]) for t in accepted if len(P) and abs(P[:, 0] - t).min() < 0.1]
        vw = cv2.VideoWriter(str(folder / "vue2d.mp4"), cv2.VideoWriter_fourcc(*"mp4v"), 30, (960, 540))
        for t in np.arange(times[0], times[-1], 1 / 30):
            vw.write(view2d(pts, shots, t, (step_of(t) or {"text": ""})["text"], list(pts)))
        vw.release()
    return report
