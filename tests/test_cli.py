"""`ripostecam jouer` et `live` de bout en bout, avec fausse caméra et faux micro, en temps réel."""
import json
import socket
import sys
import threading
import time
import types

import cv2
import numpy as np
import pytest

from ripostecam import cli, live, trigger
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
