"""Rechargement reconnu : suites d'inclinaisons fabriquées, puis images et sons de synthèse dans le moteur."""
import cv2
import numpy as np
import pytest

from ripostecam.config import Config
from ripostecam.engine import Engine
from ripostecam.geometry import aim_pose, camera_in_screen
from ripostecam.reload import ReloadWatch, lean
from ripostecam.trigger import RATE, Click, ClickDetector
from ripostecam.weapon import chevron
from scene import render
from test_trigger import click, learned

FPS = 30


def quad(deg):
    a = np.radians(deg)
    return np.array([[-1, -1], [1, -1], [1, 1], [-1, 1]]) @ [[np.cos(a), -np.sin(a)], [np.sin(a), np.cos(a)]] * 20 + 300


def play(angles, clicks=()):
    """angles : [(durée, degrés, ou None hors de l'image)] ; clicks : [(instant, écart en dB)]. Instants des rechargements reconnus."""
    watch, out, t, todo = ReloadWatch(), [], 0.0, list(clicks)
    for lasts, deg in angles:
        for _ in range(round(lasts * FPS)):
            while todo and todo[0][0] <= t:
                at, gap = todo.pop(0)
                if watch.sound(at, gap):
                    out.append(round(at, 2))
            if watch.image(t, {} if deg is None else {1: quad(deg)}):
                out.append(round(t, 2))
            t += 1 / FPS
    return out


def test_inclinaison_lue_sur_les_coins():
    for deg in (-90, -35, 0, 12, 70, 130):
        assert lean({0: quad(deg)}) == pytest.approx(abs(deg), abs=0.1)


@pytest.mark.parametrize("deg", [-70, 45, 95])
def test_reconnu_quand_le_chargeur_claque(deg):
    assert play([(1, 5), (1.5, deg), (1, 5)], [(1.1, -25), (2.3, -4)]) == [2.3]      # retrait, puis insertion
    assert play([(1, 5), (1.5, deg), (1, 5)], [(2.0, -11), (2.3, -4)]) == [2.0]      # frottement juste avant : un seul rechargement


def test_reconnu_sans_bruit_quand_l_arme_se_redresse():
    assert play([(1, 5), (1.2, 60), (1, 5)]) == [pytest.approx(2.2, abs=0.05)]
    assert play([(1, 5), (0.6, 60), (0.4, None), (0.5, 60), (1, 5)]) == [pytest.approx(2.5, abs=0.05)]      # marqueurs cachés un instant


def test_se_pencher_derriere_un_abri_n_est_pas_un_rechargement():
    """L'arme penche avec le buste : 42° pour 25° d'épaules, mesuré sur un film. quad(-42) : épaule gauche plus basse."""
    watch = ReloadWatch()
    for i in range(120):
        t, d = i / FPS, 42 * np.sin(i / 20)
        assert not watch.image(t, {1: quad(-d)}, 0.6 * d) and not watch.leaning(t)
    assert lean({1: quad(-42)}, 25) == pytest.approx(17, abs=0.1) and lean({1: quad(42)}, -25) == pytest.approx(17, abs=0.1)
    assert lean({1: quad(60)}, 20) == pytest.approx(60, abs=0.1)      # buste penché de l'autre côté : rien à retirer
    assert lean({1: quad(-5)}, 25) == pytest.approx(0, abs=0.1)


def test_deux_chargeurs_sans_revenir_en_visee():
    assert play([(1, 5), (4, 65), (1, 5)], [(2.0, 0), (4.0, 2)]) == [2.0, 4.0]


@pytest.mark.parametrize("angles,clicks", [
    ([(4, 5)], [(1, 0), (1.2, 0), (1.4, 0)]),                              # tirs rapides
    ([(1, 5), (2, 18), (1, 5)], [(1.5, 0), (2.5, 0)]),                     # arme tenue un peu penchée
    ([(1, 5), (0.3, 60), (1, 5)], [(1.2, 0)]),                             # secousse
    ([(1, 5), (2, None), (1, 5)], [(1.8, 0)]),                             # arme baissée, ou à l'étui, qui claque
    ([(1, 5), (0.5, 70), (3, None), (1, 5)], [(1.8, 0)]),                  # posée sur le côté, puis reprise
    ([(1, 5), (1.5, 25), (1, 5)], []),
])
def test_ce_qui_n_est_pas_un_rechargement(angles, clicks):
    assert play(angles, clicks) == []


def test_le_chargeur_ne_tire_pas_dans_le_moteur():
    """Même claquement que la détente : un tir l'arme droite, un rechargement l'arme penchée, puis de nouveau un tir."""
    rng, sent, clock = np.random.default_rng(3), [], [0.0]
    eng = Engine(Config(mode="marqueurs"), lambda m: sent.append((clock[0], m["type"], m.get("why"))), photo=False)
    eng.click = learned(np.random.default_rng(3))
    screen = camera_in_screen((0, -0.2, 0), 5)
    view = {deg: cv2.cvtColor(render(eng.camera, screen.inv() @ aim_pose((0.04, 0, -1.2), (0, 0), deg), chevron(), rng), cv2.COLOR_GRAY2BGR)
            for deg in (0, 65)}
    x, hits = rng.normal(0, 0.001, int(4.5 * RATE)), (0.6, 2.4, 3.6)
    for at in hits:
        s = click(rng, 0.15)
        x[int(at * RATE):int(at * RATE) + len(s)] += s
    det, n = ClickDetector(eng.click, eng.shot, eng.listening), 0
    for i in range(0, len(x) - 127, 128):
        clock[0] = i / RATE
        if n / 15 + 0.04 <= clock[0]:
            eng.frame(view[65 if 1.3 < n / 15 < 3.0 else 0], n / 15)
            n += 1
        for c in det.feed(x[i:i + 128], i / RATE):
            eng.sound(c)
    got = lambda kind: [t for t, k, _ in sent if k == kind]
    assert got("bang") == [pytest.approx(0.6, abs=0.02), pytest.approx(3.6, abs=0.02)]
    assert got("reload") == [pytest.approx(2.44, abs=0.03)]
    assert "arme penchée" in {why for _, _, why in sent}
    eng._bang, eng._bang_end = 10.0, 10.2      # une détonation du stand ne recharge pas, même l'arme penchée
    for k in range(8):
        eng.frame(view[65], 9.5 + k / 15)
    eng.sound(Click(10.05, eng.click.level, verdict="son du stand"))
    assert len(got("reload")) == 1
