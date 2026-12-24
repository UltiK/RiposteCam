"""Faux suivi pour essayer le stand sans caméra : visée tremblante et tirs réguliers, par le vrai protocole UDP.

Usage : python tools/fake_tracker.py [durée_s] [intervalle_tirs_s]
"""
import json
import socket
import sys
import time

import numpy as np

from ripostecam.preview import Preview

duration = float(sys.argv[1]) if len(sys.argv) > 1 else 60
every = float(sys.argv[2]) if len(sys.argv) > 2 else 1.5
tx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
rx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
rx.bind(("127.0.0.1", 5006))
rx.setblocking(False)
send = lambda m: tx.sendto(json.dumps(m).encode(), ("127.0.0.1", 5005))
rng = np.random.default_rng(4)
BODY = {"nez": [.5, .2, 1], "oreille_g": [.53, .2, 1], "oreille_d": [.47, .2, 1],
        "epaule_g": [.6, .35, 1], "epaule_d": [.4, .35, 1], "coude_g": [.64, .5, 1], "coude_d": [.36, .5, 1],
        "poignet_g": [.51, .47, 1], "poignet_d": [.49, .47, 1], "hanche_g": [.56, .72, 1], "hanche_d": [.44, .72, 1]}
preview = Preview(lambda part: tx.sendto(part, ("127.0.0.1", 5007)))
camera, micro, turned = "Webcam", "", 0
t0 = last = time.monotonic()
pos, hist, learn, calib, lean, n = np.array([0.5, 0.5]), [], None, False, None, 0
while time.monotonic() - t0 < duration:
    now = time.monotonic()
    pos += (np.array([0.5, 0.5]) - pos) * 0.05 + rng.normal(0, 0.002, 2)
    hist = [h for h in hist if now - h[0] < 1.2] + [(now, *pos)]
    send({"type": "aim", "valid": True, "x": pos[0], "y": pos[1], "source": "marqueurs"})
    if lean and n % 2 == 0:      # droit 4 s, puis penché 2 s d'un côté, 2 s de l'autre
        side = 0 if now - lean < 4 else np.clip(3 * np.sin((now - lean) * np.pi / 2), -1, 1)
        send({"type": "head", "seen": True, "x": 0.02 + 0.2 * side + rng.normal(0, 0.0004), "width": 0.17, "face": 0.067, "age": 0.06,
              "y": 0.1 - 0.18 * max(0, np.sin((now - lean - 4) * np.pi / 6)) * (now - lean > 4) + rng.normal(0, 0.0004)})
    if now - last > every:
        last = now
        if learn is not None:
            learn += 1
            send({"type": "learn", "count": learn, "total": 5})
            if learn == 5:
                learn = None
                send({"type": "learn_done"})
        elif calib:
            send({"type": "calib_shot", "valid": True, "seen": ["marqueurs"]})
        else:
            send({"type": "bang", "age": 0.005})
            send({"type": "shot", "valid": True, "x": pos[0], "y": pos[1], "age": 0.03,
                  "trace": [[h[0] - now, h[1], h[2]] for h in hist if now - h[0] < 1]})
            send({"type": "noise", "why": "trop faible", "gap": -18})
    n += 1
    if n % 30 == 0:
        send({"type": "status", "mode": "auto", "seen": {"marqueurs": True, "photo": False}, "mic": "Micro MacBook Pro",
              "wireless": False, "sound_lost": 0, "speaker": None, "learned": True,
              "calibrated": ["marqueurs"], "leant": True, "fps": 60, "compute_ms": 7.2, "body": BODY, "body_fps": 30,
              "camera": camera, "opening": False, "problem": "", "size": [1920, 1080], "rotation": turned, "mic_wanted": micro})
    if preview.due():
        preview.submit(np.full((360, 640, 3), 70, np.uint8), {
            "tags": {"0": [[.44, .42], [.49, .42], [.49, .5], [.44, .5]], "1": [[.5, .42], [.55, .42], [.55, .5], [.5, .5]]},
            "barrel": [[.5, .4], [.5, .44]], "source": "marqueurs", "place": [2, -4, 75], "roll": 3, "shoulders": 1, "body": BODY, "motion": {"blur": 9.4, "exposure": 0.0083, "lost": 0.031, "hole": 0.085}, "level": -30})
    try:
        m = json.loads(rx.recv(65536))
        learn = 0 if m["cmd"] == "learn" else learn
        if m["cmd"] == "watch":
            preview.ask()
        elif m["cmd"] == "devices":
            send({"type": "devices", "cameras": ["Webcam", "iPhone"], "mics": ["Micro MacBook Pro", "Micro iPhone"]})
        elif m["cmd"] in ("camera", "mic", "rotation"):
            camera, micro, turned = m.get("name", camera) if m["cmd"] == "camera" else camera, \
                m["name"] if m["cmd"] == "mic" else micro, m.get("value", turned)
        if m["cmd"] == "lean":
            lean = now if m["on"] else None
        calib = {"calib_start": True, "calib_cancel": False, "calib_finish": False}.get(m["cmd"], calib)
        if m["cmd"] == "calib_finish":
            send({"type": "calib_done", "ok": True, "result": {"marqueurs": {"error_cm": 0.9, "shots": 15, "rejected": 0}}})
    except BlockingIOError:
        pass
    time.sleep(1 / 60)
