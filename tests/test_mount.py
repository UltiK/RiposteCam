import numpy as np
import pytest

from ripostecam.geometry import Camera, aim_pose, camera_in_screen
from ripostecam.marker import MarkerTracker
from ripostecam.mount import fit, tags_for
from scene import render


def test_pli_et_champ_retrouves():
    """Cas relevé sur une vraie vidéo : pli à 100°, marge de 7,2 mm et champ de 57,5°, contre 90°, 6 mm et 70° supposés."""
    rng = np.random.default_rng(4)
    cam, tags, screen = Camera.from_fov(1620, 1080, 57.5), tags_for(100, 7.2), camera_in_screen((0, -0.10, 0), 5)
    images = []
    for _ in range(30):
        muzzle = np.array([0, 0, -0.95]) + rng.uniform(-0.12, 0.12, 3)
        images.append(render(cam, screen.inv() @ aim_pose(muzzle, rng.uniform(-0.3, 0.3, 2)), tags, rng))
    seen = [f for g in images if len(f := MarkerTracker(cam)._detect(g, (0, 0, 1620, 1080))) == 2]
    fold, margin, fov, err = fit(seen, cam.size)
    print(f"pli {fold:.1f}, marge {margin:.1f}, champ {fov:.1f}, écart {err:.2f} px")
    assert abs(fold - 100) < 1 and abs(margin - 7.2) < 0.3 and abs(fov - 57.5) < 2
    measured = MarkerTracker(Camera.from_fov(1620, 1080, fov), tags_for(fold, margin))
    assert sum(measured.track(g) is not None for g in images) >= len(seen)


def test_trop_peu_d_images():
    with pytest.raises(ValueError):
        fit([], (1620, 1080))
