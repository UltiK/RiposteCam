"""Choix de la caméra, réglages propres à chacune, image tournée."""
import sys
from types import SimpleNamespace

import cv2
import numpy as np
import pytest

from ripostecam import camera, devices, trigger
from ripostecam.calibration import Calibration
from ripostecam.config import Config
from ripostecam.engine import Engine
from ripostecam.geometry import Camera, aim_pose, camera_in_screen
from ripostecam.weapon import chevron
from scene import render

FOUND = [{"index": 0, "name": "Webcam"}, {"index": 1, "name": "iPhone"}]


@pytest.fixture
def plugged(monkeypatch):
    """Caméras qui répondent, {numéro: (largeur, hauteur)}."""
    sizes = {0: (1920, 1080), 1: (1920, 1080)}

    class Cap:
        def __init__(self, i):
            self.i = i

        def set(self, *_):
            pass

        def read(self):
            return self.i in sizes, np.zeros((*sizes.get(self.i, (1, 1))[::-1], 3), np.uint8)

        def release(self):
            pass
    monkeypatch.setattr(camera.cv2, "VideoCapture", Cap)
    return sizes


def test_chaque_camera_garde_ses_reglages(plugged, tmp_path):
    cfg = Config(hfov_deg=66.9, calibrations={"marqueurs": {"rvec": [0, 0, 0], "t": [0, 0, 0]}})      # d'avant les noms
    camera.adopt(cfg, camera.connect(cfg, FOUND))
    assert (cfg.camera_name, cfg.hfov_deg, list(cfg.calibrations)) == ("Webcam", 66.9, ["marqueurs"])
    camera.adopt(cfg, camera.connect(cfg, FOUND, "iPhone"))
    assert (cfg.camera, cfg.camera_name, cfg.hfov_deg, cfg.calibrations) == (1, "iPhone", 70.0, {})
    cfg.turn(90)
    assert (cfg.width, cfg.height) == (1080, 1920)
    cfg.camera_wanted = "iPhone"
    cfg.save(tmp_path / "c.json")
    cfg = Config.load(tmp_path / "c.json")
    source = camera.connect(cfg, [{"index": 0, "name": "iPhone"}, {"index": 1, "name": "Webcam"}])      # numéros échangés
    camera.adopt(cfg, source)
    assert source.index == 0 and source.size == (1080, 1920) and cfg.rotation == 90
    camera.adopt(cfg, camera.connect(cfg, FOUND, "Webcam"))
    assert (cfg.hfov_deg, list(cfg.calibrations), cfg.width, cfg.rotation) == (66.9, ["marqueurs"], 1920, 0)


def test_camera_absente(plugged):
    cfg = Config(camera_wanted="iPhone")
    del plugged[1]
    assert camera.connect(cfg, FOUND).name == "Webcam"      # au démarrage, une autre la remplace
    with pytest.raises(OSError):
        camera.connect(cfg, FOUND, "iPhone")
    cfg.asked_camera = 1
    with pytest.raises(OSError):
        camera.connect(cfg, FOUND)


def test_ligne_de_commande(plugged):
    cfg = Config(camera_name="Webcam", hfov_deg=66.9)
    cfg.asked_camera, cfg.asked = 1, {"hfov_deg": 50.0}
    camera.adopt(cfg, camera.connect(cfg, FOUND))
    assert (cfg.camera_wanted, cfg.hfov_deg, cfg.cameras["Webcam"]["hfov_deg"]) == ("iPhone", 50.0, 66.9)
    camera.adopt(cfg, camera.connect(cfg, FOUND, "Webcam"))
    assert cfg.hfov_deg == 66.9


@pytest.mark.parametrize("turn", [90, 180, 270])
def test_image_tournee_meme_visee(turn):
    """La même scène, filmée de travers puis redressée, donne le même point visé et la même inclinaison."""
    cam, target = camera_in_screen((0.03, -0.2, 0.01), 9, -2), (0.08, -0.04)
    cfg = Config(width=1920, height=1080, mode="marqueurs",
                 calibrations={"marqueurs": Calibration(cam, (0.01, 0.014), 0.01, 0.01).to_dict()})
    pose = cam.inv() @ aim_pose((0.05, 0.02, -0.9), target, 12)
    img = cv2.cvtColor(render(Camera.from_fov(1920, 1080, 70), pose, chevron(), np.random.default_rng(1), noise=1), cv2.COLOR_GRAY2BGR)
    eng = Engine(cfg, photo=False)
    seen = []
    for degrees in (0, turn, 0):
        cfg.turn(degrees)
        eng.use_camera()
        view = cv2.rotate(img, camera.TURNS[degrees]) if degrees else img
        assert view.shape[:2] == (cfg.height, cfg.width) and eng.frame(view, 1.0) == "marqueurs"
        seen.append([*eng.aim.at(1.0), eng.view()["roll"]])
    assert np.abs(np.array(seen)[:, :2] - seen[0][:2]).max() < 0.002 and np.ptp(seen, 0)[2] < 0.3
    assert seen[0][2] == pytest.approx(12, abs=1) and cfg.hfov_deg == pytest.approx(70)


def test_vue_de_debogage():
    cam = camera_in_screen((0, -0.2, 0), 5)
    eng = Engine(Config(width=1280, height=720, mode="marqueurs", calibrations={"marqueurs": Calibration(cam, (0, 0), 0.01, 0.01).to_dict()}), photo=False)
    assert eng.view()["source"] == "" and "place" not in eng.view()
    img = render(eng.camera, cam.inv() @ aim_pose((0.10, 0.05, -0.8), (0, 0), -20), chevron(), np.random.default_rng(1), noise=1)
    eng.frame(cv2.cvtColor(img, cv2.COLOR_GRAY2BGR), 1.0)
    v = eng.view()
    assert v["place"] == pytest.approx([10, -5, 80], abs=1.5) and v["roll"] == pytest.approx(-20, abs=1.5) and len(v["tags"]) == 2
    assert v["barrel"][0][0] < 0.5      # à sa droite, donc à gauche de l'image


def test_noms():
    got = devices.named([(0, "Caméra de «\xa0iPhone\xa0»"), (2, "Webcam"), (3, "Webcam")])
    assert [c["name"] for c in got] == ["Caméra de « iPhone »", "Webcam", "Webcam (2)"] and got[2]["index"] == 3


def test_micro_choisi_par_son_nom(monkeypatch):
    import sys
    import types
    monkeypatch.setitem(sys.modules, "sounddevice", types.SimpleNamespace())
    monkeypatch.setattr(trigger, "current_devices", lambda: ({"name": "Micro\xa0MacBook", "index": 0}, None))
    monkeypatch.setattr(trigger, "microphones", lambda: [{"index": 4, "name": "Micro iPhone"}])
    pick = lambda name: trigger.choose(Config(microphone=name))[0]
    assert pick("Micro iPhone")["index"] == 4 and pick("Débranché")["name"] == pick(None)["name"] == "Micro MacBook"


class Mode:
    """Mode d'une caméra, tel que macOS le décrit."""
    def __init__(self, w, h, most):
        self.formatDescription = lambda: SimpleNamespace(width=w, height=h)
        self.videoSupportedFrameRateRanges = lambda: [SimpleNamespace(maxFrameRate=lambda: most, minFrameDuration=lambda: 1 / most)]


@pytest.mark.parametrize("modes, fps, chosen, each", [
    ([(1280, 720, 60), (1920, 1080, 30), (1920, 1080, 60.0002)], 60, 2, 1 / 60.0002),      # un iPhone
    ([(1920, 1080, 120), (1920, 1080, 30)], 60, 0, 1 / 60),
    ([(1280, 720, 60), (1920, 1080, 30), (1920, 1080, 60)], 30, 1, None),
    ([(1280, 720, 60), (1920, 1080, 30)], 60, 1, None),      # une webcam : la taille passe d'abord
])
def test_mode_rapide_sur_mac(monkeypatch, plugged, modes, fps, chosen, each):
    """Mesuré sur un vrai iPhone : régler la taille avec OpenCV remet le mode à 30 images/s."""
    modes = [Mode(*m) for m in modes]
    device = SimpleNamespace(active=modes[1], each=None, formats=lambda: modes, lockForConfiguration_=lambda _: (True, None),
                             unlockForConfiguration=lambda: None, setActiveVideoMinFrameDuration_=lambda d: None)
    device.activeFormat = lambda: device.active
    device.setActiveFormat_ = lambda f: setattr(device, "active", f)
    device.setActiveVideoMaxFrameDuration_ = lambda d: setattr(device, "each", d)
    fakes = {"AVFoundation": SimpleNamespace(AVCaptureDevice=SimpleNamespace(deviceWithUniqueID_={"B": device}.get)),
             "CoreMedia": SimpleNamespace(CMVideoFormatDescriptionGetDimensions=lambda d: d, CMTimeMake=lambda n, d: n / d),
             "cv2_enumerate_cameras": SimpleNamespace(enumerate_cameras=lambda api: [SimpleNamespace(index=api, path="A"), SimpleNamespace(index=api + 1, path="B")])}
    for name, module in fakes.items():
        monkeypatch.setitem(sys.modules, name, module)
    monkeypatch.setattr(camera.sys, "platform", "darwin")

    def reset(cap, *_):
        device.active, device.each = modes[1], None
    monkeypatch.setattr(camera.cv2.VideoCapture, "set", reset)
    camera.Source(1, "iPhone", (1920, 1080), fps)
    assert device.active is modes[chosen] and device.each == each
    assert not camera.quicken(5, fps)      # caméra inconnue : rien ne casse


def test_mode_rapide_qui_ne_repond_pas(plugged, monkeypatch):
    """L'ouverture ordinaire prend le relais."""
    opened, clock = [], [0.0]
    plain = camera.cv2.VideoCapture

    def capture(i):
        cap = plain(i)
        opened.append(cap)
        if len(opened) == 1:
            cap.read = lambda: (False, None)
        return cap
    monkeypatch.setattr(camera.cv2, "VideoCapture", capture)
    monkeypatch.setattr(camera, "quicken", lambda *_: True)
    monkeypatch.setattr(camera.time, "sleep", lambda s: clock.__setitem__(0, clock[0] + s))
    monkeypatch.setattr(camera.time, "monotonic", lambda: clock[0])
    assert camera.Source(1, "iPhone", (1920, 1080), 60).size == (1920, 1080) and len(opened) == 2


def test_chaque_ecran_garde_sa_calibration(plugged, tmp_path):
    """Mac puis télé, avec deux caméras : chaque couple a la sienne ; celles d'avant les noms d'écran restent au Mac."""
    def cal(x):
        return {"marqueurs": Calibration(camera_in_screen((x, -0.2, 0), 5), (0, 0), 0.01, 0.01).to_dict()}

    cfg = Config(camera_name="Webcam", calibrations=cal(0.0), cameras={"iPhone": {"calibrations": cal(0.1)}})
    eng = Engine(cfg, photo=False)
    where = lambda: round(float(eng.cal["marqueurs"].camera_in_screen.t[0]), 3) if cfg.calibrations else None
    show = lambda name, w: eng.command({"cmd": "screen", "w": w, "h": w * 0.6, "name": name})

    def film(name):
        camera.adopt(cfg, camera.connect(cfg, FOUND, name))
        eng.use_camera()

    show("Mac", 0.316)
    assert where() == 0.0
    eng.command({"cmd": "calib_start"})
    show("Télé", 0.96)
    assert where() is None and eng.cal["marqueurs"].camera_in_screen.t[1] == pytest.approx(-0.96 * 0.3 - 0.03)
    eng.command({"cmd": "calib_target", "x": 0.5, "y": 0.5})
    eng._calibration_shot(1.0)      # calibration interrompue par le changement d'écran : sans effet
    cfg.calibrations.update(cal(0.5))
    film("iPhone")
    assert where() is None      # la sienne a été faite sur le Mac
    show("Mac", 0.316)
    assert where() == 0.1
    cfg.save(tmp_path / "c.json")
    cfg = Config.load(tmp_path / "c.json")
    eng = Engine(cfg, photo=False)
    film("Webcam")
    show("Mac", 0.316)
    assert where() == 0.0
    tele = cfg.screens["Télé"]["marqueurs"]["rvec"]
    cfg.turn(90)
    assert cfg.screens["Télé"]["marqueurs"]["rvec"] != tele      # l'image tournée vaut pour les deux
    cfg.turn(0)
    eng.use_camera()
    show("Télé", 0.96)
    assert where() == 0.5 and cfg.screen_w_m == 0.96
    show("Télé", 0.97)
    assert where() == 0.5


def test_ancienne_calibration_rendue_a_son_ecran():
    """Premier lancement directement sur la télé : la calibration d'avant reste au Mac, pour les deux caméras."""
    cfg = Config(camera_name="Webcam", calibrations={"marqueurs": 1}, cameras={"iPhone": {"calibrations": {"marqueurs": 2}}})
    assert cfg.use_screen("Télé", "Mac") and cfg.calibrations == {} and cfg.screens == {"Mac": {"marqueurs": 1}}
    cfg.use_camera("iPhone", 1)
    assert cfg.calibrations == {} and cfg.screens == {"Mac": {"marqueurs": 2}}
    assert cfg.use_screen("Mac", "Mac") and cfg.calibrations == {"marqueurs": 2}
    cfg.use_camera("Nouvelle", 2)
    assert cfg.calibrations == {} and cfg.screen == "Mac"
