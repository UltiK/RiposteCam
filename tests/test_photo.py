import numpy as np
import pytest

from ripostecam.geometry import Camera, aim_pose, camera_in_screen
from ripostecam.photo import CROP_M, MODEL, PhotoTracker
from ripostecam.weapon import KEYPOINT_XYZ

CAM = Camera.from_fov(1920, 1080, 70)
pytestmark = pytest.mark.skipif(not MODEL.exists(), reason="réseau non fourni")


def truth():
    return camera_in_screen((0, -0.2, 0), 8).inv() @ aim_pose((0.03, 0, -1.5), (0.1, 0.05), 3)


def test_pose_exacte_malgre_deux_points_faux():
    tr, pose = PhotoTracker(CAM), truth()
    xy, sigma = CAM.project(pose.apply(KEYPOINT_XYZ)), np.full(10, 1.0)
    xy[6] += 40
    xy[9] -= 30
    sigma[[6, 9]] = 15
    got = tr._solve(xy, sigma, CROP_M * CAM.K[0, 0] / 1.5)
    assert np.degrees(np.arccos((np.trace(got.R.T @ pose.R) - 1) / 2)) < 1.0


def test_points_confondus_ou_absurdes_sans_plantage():
    tr = PhotoTracker(CAM)
    assert tr._solve(np.full((10, 2), 500.0), np.ones(10), 290) is None
    rng = np.random.default_rng(0)
    for _ in range(50):
        tr._solve(rng.uniform(0, 300, (10, 2)), rng.uniform(1, 30, 10), 290)


def test_image_unie_sans_arme():
    tr = PhotoTracker(CAM)
    assert all(tr.track(np.full((1080, 1920, 3), v, np.uint8)) is None for v in (0, 128, 255) for _ in range(4))
