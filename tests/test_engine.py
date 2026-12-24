"""Chaîne complète sans matériel : images et sons de synthèse -> messages envoyés au jeu."""
import json

import cv2
import numpy as np
import pytest

from ripostecam import engine
from ripostecam.config import Config
from ripostecam.engine import LEARN_SHOTS, Engine
from ripostecam.geometry import Pose, aim_pose, camera_in_screen
from ripostecam.live import analyse, save
from ripostecam.trigger import N_BANDS, RATE, Click
from ripostecam.weapon import chevron
from scene import render
from test_trigger import click, knock

GRID = [(.5, .5), (.12, .14), (.88, .14), (.88, .86), (.12, .86), (.5, .14), (.88, .5), (.5, .86), (.12, .5)]


def frame_for(eng, rng, xy, true_cam, bore=(0.0, 0.0), distance=1.5):
    cfg = eng.cfg
    t = ((xy[0] - .5) * cfg.screen_w_m, (xy[1] - .5) * cfg.screen_h_m)
    muzzle = np.array([0.04, 0.0, -distance]) + rng.uniform(-0.06, 0.06, 3)
    w = true_cam.inv() @ aim_pose(muzzle, t) @ Pose.from_rvec([bore[1], -bore[0], 0], np.zeros(3))
    return cv2.cvtColor(render(eng.camera, w, chevron(), rng), cv2.COLOR_GRAY2BGR)


def test_tirs_penches_refuses_si_l_arme_ne_s_est_pas_decalee():
    sent = []
    eng = Engine(Config(mode="marqueurs"), sent.append, photo=False)
    screen = camera_in_screen((0, -0.2, 0), 5)
    bore = Pose.from_rvec([0.02, -0.02, 0], np.zeros(3))
    rng, t = np.random.default_rng(3), 10.0
    eng.command({"cmd": "calib_start"})

    def fire(g, side, x, roll=0):
        nonlocal t
        t += 1
        eng.command({"cmd": "calib_target", "x": g[0], "y": g[1], "side": side})
        at = ((g[0] - .5) * eng.cfg.screen_w_m, (g[1] - .5) * eng.cfg.screen_h_m)
        muzzle = np.array([x, 0.0, -0.9]) + rng.uniform(-0.02, 0.02, 3)
        eng.poses["marqueurs"].append((t, screen.inv() @ aim_pose(muzzle, at, roll) @ bore))
        eng._calibration_shot(t)
        return sent[-1]

    assert all(fire(g, 0, 0.0)["valid"] for g in GRID)
    for side in (-1, 1):
        for x in (0.05 * side, -0.3 * side):      # presque droit, puis du mauvais côté
            assert fire((.5, .5), side, x) == {"type": "calib_shot", "valid": False, "seen": [], "straight": True}
        assert all(fire(g, side, 0.3 * side, 25 * side)["valid"] for g in GRID[:3])
    eng.command({"cmd": "calib_finish"})
    assert sent[-1]["result"]["marqueurs"]["shots"] == 15 and eng.cfg.calibrations["marqueurs"]["leant"]


def test_calibration_puis_tirs_par_les_messages_du_jeu():
    rng, sent = np.random.default_rng(5), []
    eng = Engine(Config(mode="marqueurs"), sent.append, photo=False)
    true_cam, bore = camera_in_screen((0.03, -0.20, 0.01), 9, -2), (0.010, 0.014)
    eng.command({"cmd": "learn"})
    sig = rng.normal(size=N_BANDS)
    noise = lambda t, level, verdict="tir": Click(t, level, 25.0, sig / np.linalg.norm(sig), 15.0, verdict=verdict)
    for i in range(6):
        eng.sound(noise(i, -41.0))      # arme prise en main, hors de l'image : rien à apprendre
    assert sent[-1] == {"type": "learn", "count": 0, "total": LEARN_SHOTS}
    for i in range(10, 10 + LEARN_SHOTS):
        eng.frame(frame_for(eng, rng, (.5, .5), true_cam, bore), i - 0.1)
        eng.sound(noise(i, -20.0))
    assert sent[-1]["type"] == "learn_done" and eng.click.level == -20
    t = 100.0
    eng.command({"cmd": "calib_start"})
    for g in GRID:
        eng.command({"cmd": "calib_target", "x": g[0], "y": g[1]})
        t += 1
        eng.frame(frame_for(eng, rng, g, true_cam, bore), t)
        for late in (0, 0.2):      # le retour de détente, pris pour un tir, ne valide pas la cible suivante
            eng.shot(t - 0.005 + late)
            eng.sound(noise(t - 0.005 + late, -26.0 - 100 * late))
            eng.flush_shots(t + 0.01 + late)
    assert not [m for m in sent if m["type"] == "bang"]      # pas de détonation pendant la calibration
    assert len([m for m in sent if m["type"] == "calib_shot"]) == 9
    eng.command({"cmd": "calib_finish"})
    done = sent[-1]
    assert done["type"] == "calib_done" and done["ok"]
    assert eng.click.level == -26 and eng.cfg.clicks[""]["level"] == -26      # tireur reculé entre-temps : les tirs sur cibles comptent aussi
    err = []
    for g in [(.3, .4), (.7, .3), (.62, .7), (.25, .75), (.5, .45)]:
        t += 1
        for k in range(4):
            eng.frame(frame_for(eng, np.random.default_rng(9), g, true_cam, bore), t + k / 60)
        eng.shot(t + 0.03)
        assert sent[-1]["type"] == "bang"
        shot = eng.flush_shots(t + 0.06)[0]
        assert shot["valid"] and shot["trace"]
        err.append(np.hypot((shot["x"] - g[0]) * 60, (shot["y"] - g[1]) * 34))
    print(f"calibration : {done['result']['marqueurs']}, tirs : médiane {np.median(err):.2f} cm")
    assert np.median(err) < 1.5
    json.dumps(sent)


def test_tir_sans_arme_visible_est_signale_invalide():
    sent = []
    eng = Engine(Config(mode="marqueurs"), sent.append, photo=False)
    assert eng.listening(10.0) == "strict"      # arme hors de vue : seul un tir évident doit arriver jusqu'ici
    eng.shot(10.0)
    assert sent[0]["type"] == "bang"
    assert eng.flush_shots(10.05) == []
    assert eng.flush_shots(10.2)[0]["valid"] is False


def test_impact_sans_attendre_une_image_de_plus():
    """La détonation part tout de suite ; l'impact dès qu'une image couvre l'instant du tir, à 20 ms près."""
    rng, sent = np.random.default_rng(6), []
    eng = Engine(Config(mode="marqueurs"), sent.append, photo=False)
    cam = camera_in_screen((0, -0.2, 0), 5)
    for k in range(4):
        eng.frame(frame_for(eng, rng, (.5, .5), cam), 10 + k / 30)
    eng.shot(10.115)                     # 15 ms après la dernière image
    assert [m["type"] for m in sent] == ["bang"]
    assert eng.flush_shots(10.12)[0]["valid"]
    eng.shot(10.125)                     # 25 ms après : on attend la suivante
    assert eng.flush_shots(10.13) == []
    eng.frame(np.zeros_like(frame_for(eng, rng, (.5, .5), cam)), 10 + 4 / 30)      # arme sortie du champ : on conclut quand même
    assert eng.flush_shots(10.14)[0]["valid"]


@pytest.mark.parametrize("ok", [True])
def test_analyse_d_une_seance_live(tmp_path, ok):
    """Séance fabriquée : 6 tirs, puis 6 bruits de culasse à ignorer."""
    rng = np.random.default_rng(8)
    cfg = Config(width=1280, height=720, fps=30)
    eng = Engine(cfg, photo=False)
    cam = camera_in_screen((0, -0.2, 0), 5)
    t0, n = 1000.0, 30 * 9
    steps = [{"name": "silence", "start": t0, "end": t0 + 1, "text": "Immobile", "target": None},
             {"name": "tir", "start": t0 + 1, "end": t0 + 5, "text": "Tirs", "target": None},
             {"name": "culasse", "start": t0 + 5, "end": t0 + 9, "text": "Culasse", "target": None}]
    base = [frame_for(eng, np.random.default_rng(2), (.5, .5), cam, distance=1.0) for _ in range(3)]
    vw = cv2.VideoWriter(str(tmp_path / "video.mp4"), cv2.VideoWriter_fourcc(*"mp4v"), 30, (1280, 720))
    for i in range(n):
        vw.write(base[i % 3])
    vw.release()
    audio = rng.normal(0, 0.001, int(9.5 * RATE))
    for i in range(12):
        s = click(rng) if i < 6 else knock(rng)
        a = int((1.3 + 0.6 * i + (0.3 if i >= 6 else 0)) * RATE)
        audio[a:a + len(s)] += s
    save(tmp_path, cfg, [t0 + i / 30 for i in range(n)], steps, audio, t0)
    r = analyse(tmp_path, Config(), use_body=False)
    assert r["son"]["acceptes_par_etape"] == {"silence": 0, "tir": 6, "culasse": 0}
    assert r["suivi"]["tir"]["marqueurs"] == 1.0
    assert (tmp_path / "vue2d.mp4").stat().st_size > 1000


def test_ce_que_le_micro_doit_ecouter(monkeypatch):
    rng, now = np.random.default_rng(7), 50.0
    monkeypatch.setattr(engine.time, "monotonic", lambda: now)
    eng = Engine(Config(mode="marqueurs"), photo=False)
    see = lambda xy, t: eng.frame(frame_for(eng, rng, xy, camera_in_screen((0, -0.2, 0), 5)), t)
    eng.cal["marqueurs"].camera_in_screen = camera_in_screen((0, -0.2, 0), 5)
    see((.5, 2.2), now - 0.1)
    assert eng.listening(now) == "tout"             # pas encore calibré : arme vue, donc peut-être en visée
    eng.cfg.calibrations["marqueurs"] = {}
    see((.9, .2), now - 0.1)
    assert eng.listening(now) == "tout" and eng.listening(now + 0.5) == "strict"
    see((.5, 2.2), now + 0.6)                       # arme baissée
    assert eng.listening(now + 0.62) == "strict"
    now += 1
    eng.command({"cmd": "bang"})
    see((.5, .5), now)
    assert eng.listening(now - 0.05) == "tout"      # le vrai tir, entendu juste avant : gardé
    assert eng.listening(now + 0.09) == "rien"      # la détonation des haut-parleurs
    assert eng.listening(now + 0.22) == "tout"      # tir suivant
    eng.command({"cmd": "case"})
    assert eng.listening(now + 0.22) == "net"       # la douille tinte
    eng.command({"cmd": "bang", "for": 2.0})
    eng.command({"cmd": "bang", "for": 0.0})
    assert eng.listening(now + 1.9) == "rien"       # l'instructeur parle, même si un tir part pendant ce temps
    assert eng.listening(now + 2.1) == "strict"
    eng.command({"cmd": "sensitivity", "value": "haute"})
    assert eng.listening(now + 9) == "large"
    eng.command({"cmd": "sensitivity", "value": "basse"})
    assert eng.listening(now + 9) == "net"
    eng.command({"cmd": "calib_start"})             # le réglage ne gêne pas la calibration, où l'on tire n'importe où sur l'écran
    see((.5, 2.2), now + 9)
    assert eng.listening(now + 9.1) == "tout" and eng.listening(now + 9.5) == "strict"


def test_la_photo_ne_fait_pas_croire_a_une_arme_en_main():
    """Le suivi photo voit parfois une arme absente : dès que les marqueurs servent, eux seuls comptent."""
    eng = Engine(Config(mode="auto", calibrations={}), photo=False)
    eng.poses["photo"] = [(5.0, None)]
    assert eng._in_view(5.1)
    eng.cfg.calibrations["marqueurs"] = {}
    assert not eng._in_view(5.1)
    eng.poses["marqueurs"].append((5.0, None))
    assert eng._in_view(5.1) and not eng._in_view(5.5)
    eng.cfg.mode = "photo"
    eng.poses["photo"] = [(6.0, None)]
    assert eng._in_view(6.1)


def test_un_apprentissage_par_micro():
    sent = []
    eng = Engine(Config(mode="marqueurs"), sent.append, photo=False)
    eng.use_mic("Micro du Mac")
    eng.command({"cmd": "learn"})
    for i in range(LEARN_SHOTS):
        eng.poses["marqueurs"].append((i, None))
        eng.sound(Click(i, -12.0, 25.0, np.eye(N_BANDS)[3], 15.0))
    assert eng.click.level == -12
    eng.use_mic("Casque sans fil")
    assert not eng.click.shape
    again = Engine(Config(**json.loads(json.dumps(eng.cfg.__dict__))), photo=False)
    again.use_mic("Micro du Mac")
    assert again.click.level == -12 and len(again.click.shape) == N_BANDS
