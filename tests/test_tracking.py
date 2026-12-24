import cv2
import numpy as np
import pytest

from ripostecam.aim import AimHistory
from ripostecam.calibration import default_calibration, solve
from ripostecam.geometry import Camera, Pose, aim_pose, camera_in_screen, hit_screen
from ripostecam.marker import MarkerTracker
from ripostecam.weapon import DICT, chevron, marker_sheet, tags_for
from scene import render

CAM = Camera.from_fov(1920, 1080, 70)


def test_visee_aller_retour():
    np.testing.assert_allclose(hit_screen(aim_pose((0.1, 0, -2), (0.4, -0.2), 7)), (0.4, -0.2), atol=1e-9)


def test_arme_tournee_vers_la_camera_ne_vise_pas_a_cote():
    assert hit_screen(Pose(np.diag([-1.0, 1, -1]), np.array([0, 0, -2.0]))) is None


@pytest.mark.parametrize("distance,limit_cm", [(1.0, 0.3), (1.5, 0.4), (2.0, 0.8), (3.0, 2.0)])
def test_marqueurs_bout_en_bout(distance, limit_cm):
    rng = np.random.default_rng(1)
    screen = camera_in_screen((0, -0.45, 0), 8)
    tracker, err = MarkerTracker(CAM), []
    for _ in range(25):
        target = rng.uniform([-0.5, -0.28], [0.5, 0.28])
        muzzle = np.array([0.05, -0.05, -distance]) + rng.uniform(-0.05, 0.05, 3)
        pose = tracker.track(render(CAM, screen.inv() @ aim_pose(muzzle, target, rng.uniform(-5, 5)), chevron(), rng))
        if pose is not None and (h := hit_screen(screen @ pose)) is not None:
            err.append(np.linalg.norm(h - target))
    med = 100 * np.median(err)
    print(f"{distance} m : {len(err)}/25 images, médiane {med:.2f} cm, p95 {100 * np.percentile(err, 95):.2f} cm")
    assert len(err) == 25 and med < limit_cm


def test_marqueur_flou_retrouve_grace_a_l_autre(monkeypatch):
    """En mouvement, un seul des deux marqueurs est lu : l'autre est retrouvé là où le premier l'annonce."""
    rng, screen = np.random.default_rng(4), camera_in_screen((0, -0.15, 0), 5)
    err, detect = [], MarkerTracker._detect
    for k in range(12):
        target = rng.uniform([-0.15, -0.09], [0.15, 0.09])
        img = render(CAM, screen.inv() @ aim_pose(np.array([0.3, 0.05, -0.9]), target, -25), chevron(), rng, blur=2.0)
        tracker = MarkerTracker(CAM)
        monkeypatch.setattr(tracker, "_detect", lambda *a, t=tracker, i=k % 2: {n: q for n, q in detect(t, *a).items() if n == i})
        pose = tracker.track(img)
        assert len(tracker.found) == 2 and pose is not None
        err.append(np.linalg.norm(hit_screen(screen @ pose) - target))
    print(f"un marqueur sur deux lu : médiane {100 * np.median(err):.2f} cm")
    assert np.median(err) < 0.01


def readings(rng, *shapes):
    """Coins lus par la caméra pendant que l'arme bouge ; une forme de planche (pli, marge) par image."""
    screen = camera_in_screen((0, -0.45, 0), 8)
    for shape in shapes:
        muzzle = np.array([0.05, -0.05, -1.5]) + rng.uniform(-0.1, 0.1, 3)
        weapon = screen.inv() @ aim_pose(muzzle, rng.uniform([-0.5, -0.28], [0.5, 0.28]), rng.uniform(-5, 5))
        yield weapon, {i: CAM.project(weapon.apply(c)) + rng.normal(0, 0.25, (4, 2)) for i, c in tags_for(*shape).items()}


def turned(a, b):
    """Degrés entre deux canons."""
    return np.degrees(np.arccos(np.clip(a.R[:, 2] @ b.R[:, 2], -1, 1)))


def test_planche_mal_pliee_suivie_des_la_premiere_image():
    rng, tracker = np.random.default_rng(6), MarkerTracker(CAM)
    err = [turned(tracker.locate(found), weapon) for weapon, found in readings(rng, *[(100, 7.5)] * 60)]
    print(f"planche à 100° crue à 90° : mesurée {tracker.shape.round(1)}, canon à {np.median(err[30:]):.2f}°")
    assert abs(tracker.shape[0] - 100) < 1 and abs(tracker.shape[1] - 7.5) < 0.5 and np.median(err[30:]) < 0.3


def test_planche_qui_s_ouvre_en_cours_de_seance():
    rng, tracker = np.random.default_rng(8), MarkerTracker(CAM)
    lost = sum(tracker.locate(found) is None for _, found in readings(rng, *[(90, 6)] * 60, *[(97, 7)] * 90))
    print(f"planche passée de 90 à 97° : mesurée {tracker.shape.round(1)}, {lost} images perdues sur 150")
    assert lost == 0 and abs(tracker.shape[0] - 97) < 1


def test_coin_mal_lu_ne_deforme_pas_la_planche():
    rng, tracker = np.random.default_rng(9), MarkerTracker(CAM)
    for k, (_, found) in enumerate(readings(rng, *[(94, 7)] * 90)):
        if k >= 60 and k % 3 == 0:
            found[k % 2][k % 4] += rng.choice([-1, 1], 2) * rng.uniform(6, 25)
        tracker.locate(found)
    print(f"un coin faux toutes les 3 images : planche mesurée {tracker.shape.round(1)}")
    assert abs(tracker.shape[0] - 94) < 1 and abs(tracker.shape[1] - 7) < 0.5


def test_calibration_retrouve_l_ecran_et_ecarte_un_tir_rate():
    rng = np.random.default_rng(2)
    true_cam, bore = camera_in_screen((0.04, -0.42, 0.02), 11, 3), (0.012, -0.018)
    wpn, tgt = [], []
    for i in range(12):
        t = np.array([(i % 3 - 1) * 0.45, (i // 3 % 3 - 1) * 0.25])
        muzzle = np.array([0.05, -0.05, -1.5]) + rng.uniform(-0.15, 0.15, 3)
        aimed = aim_pose(muzzle, t + rng.normal(0, 0.005, 2) + (0.3 if i == 4 else 0))
        offset = Pose.from_rvec([bore[1], -bore[0], 0], np.zeros(3))
        wpn.append(true_cam.inv() @ aimed @ offset)
        tgt.append(t)
    cal = solve(wpn, tgt, default_calibration(0.7))
    print(f"validation croisée {100 * cal.loo_m:.2f} cm, écartés {cal.rejected}")
    assert 4 in cal.rejected and cal.loo_m < 0.02


def test_relecture_a_l_instant_du_tir():
    h = AimHistory()
    for k in range(60):
        h.add(k / 30, (0.5 * k / 30, 0.0))
    np.testing.assert_allclose(h.at(1.01), (0.505, 0), atol=1e-6)
    assert h.predict(5.0) is None


def test_planche_lisible():
    img = cv2.copyMakeBorder(marker_sheet(dpi=150), 40, 40, 40, 40, cv2.BORDER_CONSTANT, value=255)
    corners, ids, _ = cv2.aruco.ArucoDetector(DICT).detectMarkers(img)
    order = [i for _, i in sorted((c[0, :, 0].mean(), int(i)) for c, i in zip(corners, ids.ravel()))]
    assert order == [1, 0]
