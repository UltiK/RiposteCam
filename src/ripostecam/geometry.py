"""Repères et projections.

Tous les repères sont directs, en mètres :
- caméra (OpenCV)  : x à droite de l'image, y vers le bas, z vers la scène ;
- écran            : origine au centre, x à droite et y en bas vus du tireur, z s'enfonce dans l'écran ;
- arme             : origine à la bouche, x à droite et y en bas vus du tireur, z vers l'avant du canon.
Une arme tenue droite face à l'écran a donc une rotation identité dans le repère écran.
"""
from dataclasses import dataclass

import cv2
import numpy as np

# Caméra posée face au tireur : son axe z est opposé à celui de l'écran.
FACING = np.diag([-1.0, 1.0, -1.0])


@dataclass
class Pose:
    """Transforme un point local en point du repère parent : p = R @ x + t."""
    R: np.ndarray
    t: np.ndarray

    def apply(self, pts):
        return np.asarray(pts) @ self.R.T + self.t

    def inv(self):
        return Pose(self.R.T, -self.R.T @ self.t)

    def __matmul__(self, other):
        return Pose(self.R @ other.R, self.R @ other.t + self.t)

    @staticmethod
    def from_rvec(rvec, t):
        return Pose(cv2.Rodrigues(np.asarray(rvec, float).reshape(3, 1))[0], np.asarray(t, float).reshape(3))

    @property
    def rvec(self):
        return cv2.Rodrigues(self.R)[0].reshape(3)


@dataclass
class Camera:
    K: np.ndarray
    dist: np.ndarray
    size: tuple  # (largeur, hauteur) en pixels

    @staticmethod
    def from_fov(width, height, hfov_deg):
        f = width / 2 / np.tan(np.radians(hfov_deg) / 2)
        K = np.array([[f, 0, width / 2], [0, f, height / 2], [0, 0, 1.0]])
        return Camera(K, np.zeros(5), (width, height))

    def project(self, pts_cam):
        pts_cam = np.asarray(pts_cam, float).reshape(-1, 1, 3)
        return cv2.projectPoints(pts_cam, np.zeros(3), np.zeros(3), self.K, self.dist)[0].reshape(-1, 2)


def camera_in_screen(position, pitch_deg=0.0, yaw_deg=0.0):
    """Pose d'une caméra tournée vers le tireur. pitch > 0 : elle regarde vers le bas."""
    p, y = np.radians([pitch_deg, yaw_deg])
    Rx = np.array([[1, 0, 0], [0, np.cos(p), np.sin(p)], [0, -np.sin(p), np.cos(p)]])
    Ry = np.array([[np.cos(y), 0, np.sin(y)], [0, 1, 0], [-np.sin(y), 0, np.cos(y)]])
    return Pose(FACING @ Ry @ Rx, np.asarray(position, float))


def aim_pose(muzzle, target_xy, roll_deg=0.0):
    """Pose de l'arme (repère écran) dont le canon vise target_xy sur le plan z = 0."""
    muzzle = np.asarray(muzzle, float)
    z = np.array([target_xy[0], target_xy[1], 0.0]) - muzzle
    z /= np.linalg.norm(z)
    x = np.cross([0, 1.0, 0], z)
    x /= np.linalg.norm(x)
    R = np.stack([x, np.cross(z, x), z], axis=1)
    r = np.radians(roll_deg)
    return Pose(R @ np.array([[np.cos(r), -np.sin(r), 0], [np.sin(r), np.cos(r), 0], [0, 0, 1]]), muzzle)


def hit_screen(weapon_in_screen, bore=(0.0, 0.0)):
    """Intersection du canon avec le plan écran (mètres), ou None s'il ne pointe pas vers l'écran.

    bore : écarts lacet/tangage (radians) entre l'axe réel du canon et celui du modèle.
    """
    d = weapon_in_screen.R @ np.array([np.tan(bore[0]), np.tan(bore[1]), 1.0])
    o = weapon_in_screen.t
    if d[2] < 0.05 or o[2] >= 0:
        return None
    return (o - d * o[2] / d[2])[:2]
