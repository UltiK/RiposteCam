"""`ripostecam jouer` et `live` de bout en bout, avec fausse caméra et faux micro, en temps réel."""
import json
import socket
import struct
import sys
import threading
import time
import types

import cv2
import numpy as np
import pytest

from ripostecam import camera, cli, devices, live, trigger
from ripostecam.calibration import Calibration
from ripostecam.config import Config
from ripostecam.geometry import Camera, aim_pose, camera_in_screen
from ripostecam.trigger import N_BANDS, RATE
from ripostecam.weapon import chevron
from scene import render
from test_trigger import click

RNG = np.random.default_rng(4)
POSE = camera_in_screen((0, -0.2, 0), 8).inv() @ aim_pose((0.02, 0, -1.2), (0.05, 0.05))
IMG = cv2.cvtColor(render(Camera.from_fov(1280, 720, 70), POSE, chevron(), RNG), cv2.COLOR_GRAY2BGR)


class FakeCap:
    name = "Webcam"

    def __init__(self, seconds):
        self.end = time.monotonic() + seconds

    def read(self):
        time.sleep(1 / 30)
        return time.monotonic() < self.end, IMG.copy()

    def release(self):
        pass


CLICKS = []


class FakeMic:
    """Un claquement toutes les 0,3 s, envoyé en temps réel au vrai détecteur."""
    def __init__(self, detector, on_event, device=None):
        self.detector, self.on_event, self.go, self.lost, self.tape = detector, on_event, True, 0, None

    def set_model(self, model):
        self.detector.model = model

    def _loop(self):
        x, n = RNG.normal(0, 0.001, int(0.3 * RATE)), 96
        shot = click(np.random.default_rng(1))
        x[4800:4800 + len(shot)] += shot[:len(x) - 4800]
        t, i = time.monotonic(), 0
        while self.go:
            if i == 4800:
                CLICKS.append(t)
            for ev in self.detector.feed(x[i:i + n].astype(np.float32), t):
                self.on_event(ev)
            i, t = (i + n) % len(x), t + n / RATE
            time.sleep(max(0, t - time.monotonic()))

    def start(self):
        threading.Thread(target=self._loop, daemon=True).start()

    def stop(self):
        self.go = False


def test_jouer_de_bout_en_bout(tmp_path, monkeypatch):
    monkeypatch.setattr(live, "open_camera", lambda cfg: FakeCap(7))
    monkeypatch.setattr(trigger, "Microphone", FakeMic)
    monkeypatch.setattr(trigger, "choose", lambda cfg: ({"name": "Micro", "index": 0}, {"name": "Haut-parleurs", "ms": 9, "wireless": False}))
    game = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    game.bind(cli.TO_GAME)
    game.settimeout(0.5)
    got, on = [], [True]

    def listen():
        asked = False
        while on[0]:
            try:
                m = json.loads(game.recv(65536))
            except socket.timeout:
                continue
            m["_recu"] = time.monotonic()
            got.append(m)
            if not asked:
                game.sendto(json.dumps({"cmd": "learn"}).encode(), cli.FROM_GAME)
                asked = True

    th = threading.Thread(target=listen)
    th.start()
    try:
        cli.run(Config(width=1280, height=720, mode="marqueurs"), tmp_path / "c.json", photo=False, body=False)
    finally:
        on[0] = False
        th.join()
        game.close()
    kinds = {k: [m for m in got if m["type"] == k] for k in {m["type"] for m in got}}
    print({k: len(v) for k, v in kinds.items()}, kinds["status"][-1])
    assert len(kinds["learn_done"]) == 1
    learned = kinds["learn_done"][0]["_recu"]
    after = [m for m in kinds["shot"] if m["_recu"] > learned]
    assert len(after) >= 5 and all(m["valid"] for m in after)
    late = {k: [1000 * min(m["_recu"] - c for c in CLICKS if c <= m["_recu"]) for m in kinds[k] if m["_recu"] > learned] for k in ("bang", "shot")}
    print({k: f"médiane {np.median(v):.1f} ms, maximum {max(v):.1f}" for k, v in late.items()})
    assert abs(len(late["bang"]) - len(after)) <= 1 and np.median(late["bang"]) < 12 and np.median(late["shot"]) < 80
    assert kinds["status"][-1]["speaker"]["ms"] == 9 and len(kinds["aim"]) > 5 * kinds["status"][-1]["fps"]
    assert kinds["status"][-1]["seen"] and kinds["status"][-1]["fps"] > 15
    assert kinds["status"][-1]["mic"] == "Micro" and kinds["status"][-1]["learned"]
    assert len(json.loads((tmp_path / "c.json").read_text())["clicks"]["Micro"]["shape"]) == N_BANDS


def test_changer_de_peripheriques_en_jouant(tmp_path, monkeypatch):
    """Le jeu demande la liste, change de caméra et de micro, tourne l'image, et reçoit la vue de débogage."""
    class Cam(FakeCap):
        unnamed, rotation = False, 0

        def __init__(self, name, index):
            super().__init__(20)
            self.name, self.index, self.size = name, index, (1280, 720)

        def read(self):
            ok, img = super().read()
            return ok, cv2.rotate(img, camera.TURNS[self.rotation]) if self.rotation else img

    def connect(cfg, found, wanted=None):
        opened.append(wanted)
        if wanted == "Panne":
            raise OSError
        time.sleep(0.3)
        return Cam(wanted, found[0]["index"])

    opened, refreshed = [], []
    first = Cam("Webcam", 0)
    monkeypatch.setattr(live, "open_camera", lambda cfg: camera.adopt(cfg, first) or first)
    monkeypatch.setattr(camera, "connect", connect)
    monkeypatch.setattr(devices, "cameras", lambda: [{"index": 1, "name": "iPhone"}])
    monkeypatch.setattr(devices, "scan", lambda: {"cameras": ["Webcam", "iPhone"], "mics": ["Micro", "Autre"]})
    monkeypatch.setattr(trigger, "Microphone", FakeMic)
    monkeypatch.setattr(trigger, "refresh", lambda: refreshed.append(1))
    monkeypatch.setattr(trigger, "choose", lambda cfg: ({"name": cfg.microphone or "Micro", "index": 0}, None))
    sock = lambda at: (s := socket.socket(socket.AF_INET, socket.SOCK_DGRAM), s.bind(at), s.settimeout(0.05))[0]
    game, eye = sock(cli.TO_GAME), sock(cli.TO_VIEW)
    eye.settimeout(5)
    tell = lambda **m: game.sendto(json.dumps(m).encode(), cli.FROM_GAME)
    status, got, failed = {}, {}, []

    def until(what, ok, seconds=15):
        end = time.monotonic() + seconds
        while time.monotonic() < end:
            try:
                m = json.loads(game.recv(65536))
                got[m["type"]] = m
                if m["type"] == "status":
                    status.clear()
                    status.update(m)
            except socket.timeout:
                pass
            if ok():
                return
        failed.append((what, dict(status)))

    def play():
        until("départ", lambda: status.get("camera") == "Webcam" and status["seen"]["marqueurs"])
        tell(cmd="devices")
        until("liste", lambda: got.get("devices", {}).get("cameras") == ["Webcam", "iPhone"])
        tell(cmd="camera", name="iPhone")
        until("iPhone", lambda: status["camera"] == "iPhone" and status["seen"]["marqueurs"])
        tell(cmd="rotation", value=90)
        until("tournée", lambda: status["size"] == [720, 1280] and status["seen"]["marqueurs"])
        tell(cmd="mic", name="Autre")
        until("micro", lambda: status["mic"] == "Autre" and status["mic_wanted"] == "Autre")
        tell(cmd="camera", name="Panne")
        until("panne", lambda: "Panne" in status["problem"] and status["camera"] == "iPhone" and not status["opening"])
        tell(cmd="watch")
        blobs = {}
        try:
            while not any(len(b) == b[0][1] for b in blobs.values()):
                p = eye.recv(65536)
                n, i, total = struct.unpack("<HBB", p[:4])
                blobs.setdefault(n, {0: (b"", total)})[i] = (p[4:], total)
            b = next(b for b in blobs.values() if len(b) == b[0][1])
            whole = b"".join(b[i][0] for i in sorted(b))
            size, = struct.unpack("<I", whole[:4])
            got["view"] = json.loads(whole[4:4 + size]), cv2.imdecode(np.frombuffer(whole[4 + size:], np.uint8), 1).shape
        except socket.timeout:
            failed.append("vue")
        first.end = 0
        done.set()

    done = threading.Event()
    cfg = Config(width=1280, height=720, mode="marqueurs", calibrations={"marqueurs": Calibration(camera_in_screen((0, -.2, 0), 8), (0, 0), .01, .01).to_dict()})
    monkeypatch.setattr(camera.Eye, "ready", stopping(camera.Eye.ready, done))
    th = threading.Thread(target=play)
    th.start()
    cli.run(cfg, tmp_path / "c.json", photo=False, body=False)
    th.join()
    game.close()
    eye.close()
    assert not failed, failed
    view, shape = got["view"]
    assert shape == (640, 360, 3) and len(view["tags"]) == 2 and view["source"] == "marqueurs" and view["level"] < 0
    assert opened == ["iPhone", "Panne", "iPhone"] and refreshed
    saved = Config.load(tmp_path / "c.json")
    assert saved.camera_name == "iPhone" and saved.rotation == 90 and saved.microphone == "Autre" and not saved.calibrations
    assert saved.cameras["Webcam"]["calibrations"]["marqueurs"] and saved.cameras["Webcam"]["rotation"] == 0


def stopping(ready, done):
    """Fait croire à une caméra perdue, seule façon d'arrêter le suivi sans le jeu."""
    def f(self):
        if done.is_set():
            self.lost = True
        return ready(self)
    return f


@pytest.mark.skipif(sys.platform == "win32", reason="le faux jeu est un script Unix")
def test_jouer_ouvre_le_stand_et_s_arrete_avec_lui(tmp_path, monkeypatch, capfd):
    monkeypatch.setattr(live, "open_camera", lambda cfg: FakeCap(20))
    monkeypatch.setattr(trigger, "Microphone", FakeMic)
    monkeypatch.setattr(trigger, "choose", lambda cfg: ({"name": "Micro", "index": 0}, None))
    game = tmp_path / "Godot"
    game.write_text(f"""#!{sys.executable}
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind({cli.TO_GAME})
s.settimeout(5)
print("jeu ouvert", sys.argv[1:], s.recv(65536)[:20], flush=True)
""")
    game.chmod(0o755)
    play = lambda: cli.run(Config(width=1280, height=720, mode="marqueurs"), tmp_path / "c.json", photo=False, body=False, godot=str(game))
    t = time.monotonic()
    play()
    out = capfd.readouterr().out
    assert "jeu ouvert" in out and str(cli.STAND) in out and "caméra ne répond plus" not in out
    assert time.monotonic() - t < 8 and (tmp_path / "c.json").exists()
    for port in (cli.TO_GAME, cli.FROM_GAME):      # jeu ou suivi déjà ouvert : rien d'autre ne démarre
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.bind(port)
            with pytest.raises(SystemExit, match="déjà ouvert"):
                play()
    assert "jeu ouvert" not in capfd.readouterr().out


def test_live_enregistre_puis_analyse(tmp_path, monkeypatch):
    """Vrai enregistreur, fausse caméra et faux flux audio : l'horodatage image/son doit tenir."""
    class Stream:
        time, latency = 0.0, 0.0

        def __init__(self, callback, blocksize, **_):
            self.cb, self.n, self.go = callback, blocksize, True

        def _loop(self):
            x = RNG.normal(0, 0.001, int(0.5 * RATE))
            shot = click(np.random.default_rng(1))
            x[9600:9600 + len(shot)] += shot[:len(x) - 9600]
            x = np.tile(x, 20)
            t0, i = time.monotonic(), 0
            while self.go:
                time.sleep(max(0, t0 + (i + self.n) / RATE - time.monotonic()))
                block = x[i:i + self.n, None].astype(np.float32)
                self.cb(block, self.n, types.SimpleNamespace(inputBufferAdcTime=-self.n / RATE), None)
                i += self.n

        def __enter__(self):
            threading.Thread(target=self._loop, daemon=True).start()

        def __exit__(self, *_):
            self.go = False

    monkeypatch.setitem(sys.modules, "sounddevice", types.SimpleNamespace(InputStream=Stream))
    monkeypatch.setattr(trigger, "choose", lambda cfg: ({"name": "Micro", "index": 0}, None))
    monkeypatch.setattr(live, "open_camera", lambda cfg: FakeCap(30))
    for f in ("namedWindow", "setWindowProperty", "imshow", "destroyAllWindows"):
        monkeypatch.setattr(cv2, f, lambda *a: None)
    monkeypatch.setattr(cv2, "waitKey", lambda _: -1)
    cfg = Config(width=1280, height=720, fps=30, mode="marqueurs", clicks={"Micro": {"shape": [1.0]}})
    out = live.record(cfg, tmp_path, [("tir", 4, "Tirs", (.5, .5)), ("coins", 1, "Coin", (.1, .1))])
    r = live.analyse(out, cfg, use_body=False)
    print(json.dumps(r, ensure_ascii=False)[:1500])
    assert r["son"]["acceptes_par_etape"]["tir"] in (7, 8) and r["son"]["micro"] == "Micro"
    assert cfg.clicks == {"Micro": {"shape": [1.0]}}      # le son appris dans le stand n'est pas remplacé
    assert r["suivi"]["tir"]["marqueurs"] == 1.0


def test_changer_de_rendu():
    """Le jeu demande par son code de sortie à être rouvert ; un rendu avancé qui ne démarre pas ramène au simple."""
    assert cli.next_render(44, "simple", 300) == "avance"
    assert cli.next_render(43, "avance", 300) == "simple"
    assert cli.next_render(0, "avance", 3) is None
    assert cli.next_render(1, "avance", 3) == "simple"
    assert cli.next_render(1, "avance", 300) is None
    assert cli.next_render(1, "simple", 3) is None


def test_lancer_le_jeu(monkeypatch):
    seen = {}
    monkeypatch.setattr(cli.subprocess, "Popen", lambda c, env: seen.update(c=c, env=env))
    cli.launch("godot", "simple")
    assert seen["c"] == ["godot", "--path", str(cli.STAND)] and seen["env"]["RIPOSTECAM"] == "1"
    cli.launch("godot", "avance")
    assert seen["c"][-2:] == ["--rendering-method", "forward_plus"]
