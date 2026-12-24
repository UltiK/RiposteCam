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
    assert tracker().stance(SIZE) == pytest.approx((0, .2, 0))
    x, _, tilt = tracker(oreille_g=(.72, .3, 1), oreille_d=(.68, .3, 1), epaule_g=(.6, .55, 1)).stance(SIZE)
    assert x == pytest.approx(-.2) and tilt == pytest.approx(8, abs=.1)      # vers sa gauche, épaule gauche plus basse


@pytest.mark.parametrize("lost", [{"nez": (.5, -.01, 1)}, {"nez": (.5, .3, .2)}, {"epaule_d": (.4, .5, .3)}])
def test_corps_mal_vu(lost):
    assert tracker(**lost).stance(SIZE) is None


def test_le_jeu_ne_recoit_la_tete_que_s_il_la_demande():
    sent = []
    eng = Engine(Config(mode="marqueurs"), sent.append, photo=False)
    eng.stance(0, (.1, .2, 9))
    assert not sent and eng.shoulders == 9
    eng.command({"cmd": "lean", "on": True})
    eng.stance(0, (.1, .2, 9))
    eng.stance(0, None)
    assert [(m["type"], m["seen"], m.get("x")) for m in sent] == [("head", True, .1), ("head", False, None)] and eng.shoulders == 0
