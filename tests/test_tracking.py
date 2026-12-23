import cv2
import numpy as np
import pytest

from ripostecam.aim import AimHistory
from ripostecam.calibration import default_calibration, solve
from ripostecam.geometry import Camera, Pose, aim_pose, camera_in_screen, hit_screen
from ripostecam.marker import MarkerTracker
from ripostecam.weapon import DICT, chevron, marker_sheet
from scene import render

CAM = Camera.from_fov(1920, 1080, 70)


def test_visee_aller_retour():
    np.testing.assert_allclose(hit_screen(aim_pose((0.1, 0, -2), (0.4, -0.2), 7)), (0.4, -0.2), atol=1e-9)


def test_arme_tournee_vers_la_camera_ne_vise_pas_a_cote():
    assert hit_screen(Pose(np.diag([-1.0, 1, -1]), np.array([0, 0, -2.0]))) is None


# 3 m est hors de la plage conseillée en 1080p : des images y sont perdues.
@pytest.mark.parametrize("distance,limit_cm,min_seen", [(1.0, 0.5, 23), (1.5, 1.0, 23), (2.0, 1.5, 23), (3.0, 4.0, 20)])
def test_marqueurs_bout_en_bout(distance, limit_cm, min_seen):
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
    assert len(err) >= min_seen and med < limit_cm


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
