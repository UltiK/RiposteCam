"""Place du corps dans l'image, d'après des points donnés : ni modèle ni MediaPipe."""
import pytest

from ripostecam.body import BodyTracker
from ripostecam.config import Config
from ripostecam.engine import Engine

SIZE = (1600, 900)


def tracker(**points):
    b = BodyTracker.__new__(BodyTracker)
    b.points = {"nez": (.5, .3, 1), "oreille_g": (.52, .3, 1), "oreille_d": (.48, .3, 1), "epaule_g": (.6, .5, 1), "epaule_d": (.4, .5, 1), **points}
    return b


def test_place_de_la_tete():
    assert tracker().stance(SIZE) == pytest.approx((0, .2, 0, .2 * 9 / 16, .04))
    x, _, tilt, _, _ = tracker(oreille_g=(.72, .3, 1), oreille_d=(.68, .3, 1), epaule_g=(.6, .55, 1)).stance(SIZE)
    assert x == pytest.approx(-.2) and tilt == pytest.approx(8, abs=.1)      # vers sa gauche, épaule gauche plus basse


@pytest.mark.parametrize("lost", [{"nez": (.5, -.01, 1)}, {"nez": (.5, 1.02, 1)}, {"nez": (.5, .3, .2)}])
def test_corps_mal_vu(lost):
    assert tracker(**lost).stance(SIZE) is None


def test_accroupi():
    x, width, tilt, y, face = tracker(nez=(.5, .8, 1), oreille_g=(.52, .8, 1), oreille_d=(.48, .8, 1), epaule_g=(.6, 1.02, .2), epaule_d=(.4, 1.02, .2)).stance(SIZE)
    assert (x, width, tilt, face) == pytest.approx((0, 0, 0, .04)) and y == pytest.approx(-.3 * 9 / 16)      # épaules hors de l'image : la tête suffit


def test_le_jeu_ne_recoit_la_tete_que_s_il_la_demande():
    sent = []
    eng = Engine(Config(mode="marqueurs"), sent.append, photo=False)
    eng.stance(0, (.1, .2, 9, .05, .04))
    assert not sent and eng.shoulders == 9
    eng.command({"cmd": "lean", "on": True})
    eng.stance(0, (.1, .2, 9, .05, .04))
    eng.stance(0, None)
    assert [(m["type"], m["seen"], m.get("x"), m.get("y"), m.get("face")) for m in sent] == [("head", True, .1, .05, .04), ("head", False, None, None, None)] and eng.shoulders == 0
