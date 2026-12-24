"""Commandes : ripostecam verifier | support | jouer | live | analyser"""
import argparse
import json
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

import numpy as np

from .config import DEFAULT, Config

TO_GAME, FROM_GAME = ("127.0.0.1", 5005), ("127.0.0.1", 5006)
CALIBRATION_SOUND = Path("data/calibration/son.wav")
STAND = Path(__file__).parents[2] / "game"


def run(cfg, path, photo=True, body=True, godot=None):
    """Suivi en direct, envoyé au stand par UDP local. Avec godot, ouvre aussi le stand et s'arrête quand on le quitte."""
    from . import trigger
    from .engine import Engine
    from .live import open_camera, save_sound
    tx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    rx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        if godot:
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
                s.bind(TO_GAME)
        rx.bind(FROM_GAME)
    except OSError:
        raise SystemExit("RiposteCam est déjà ouvert. Quittez le jeu et fermez les autres fenêtres du Terminal, puis relancez.")
    rx.settimeout(0.2)
    send = lambda m: tx.sendto(json.dumps(m).encode(), TO_GAME)
    cap = open_camera(cfg)
    eng = Engine(cfg, send, photo=photo)
    # « wake » : une image, un tir ou un ordre du stand vient d'arriver. Le fil audio passe devant les calculs au bout de 1 ms au plus.
    lock, sounds, orders, latest, wake = threading.Lock(), [], [], [None, 0.0], threading.Event()
    stop = threading.Event()
    sys.setswitchinterval(0.001)

    def grab():  # ne garde que la dernière image : aucune file d'attente, donc aucun retard accumulé
        while not stop.is_set():
            ok, img = cap.read()
            if not ok:
                stop.set()
                break
            with lock:
                latest[:] = [img, time.monotonic() - cfg.camera_delay_ms / 1000]
            wake.set()

    def listen():
        while not stop.is_set():
            try:
                m = json.loads(rx.recv(65536))
            except (OSError, ValueError):
                continue
            if m.get("cmd") in ("bang", "case"):      # son joué par le stand : le micro doit le savoir tout de suite
                eng.command(m)
            else:
                orders.append(m)
                wake.set()

    def shot(t):
        eng.shot(t)
        wake.set()

    threads = [threading.Thread(target=f, daemon=True) for f in (grab, listen)]
    for th in threads:
        th.start()
    mic = speaker = None
    try:
        found, speaker = trigger.choose(cfg)
        eng.use_mic(found["name"])
        mic = trigger.Microphone(trigger.ClickDetector(eng.click, shot, eng.listening), sounds.append, found["index"])
        eng.on_click_model = mic.set_model
        mic.start()
        print("Micro :", found["name"])
        if trigger.WIRELESS.search(found["name"]):
            print("Micro sans fil : tirs en retard et son étouffé. Choisissez celui de l'ordinateur dans les réglages du son du système.")
        elif not eng.click.shape:
            print("Le son de vos tirs n'est pas encore appris avec ce micro : faites la calibration dans le stand.")
    except Exception as e:
        mic = None
        print("Micro indisponible, aucun tir ne sera détecté :", e)
    if speaker and speaker["wireless"]:
        print(f"Sortie son sans fil ({speaker['name']}) : la détonation arrivera en retard. Préférez un casque filaire.")
    bt = None
    if body:
        try:
            from .body import BodyTracker
            bt = BodyTracker(seen=eng.stance)
            bt.start()
        except Exception as e:
            print("Suivi du corps désactivé :", e)
    print(f"Suivi actif ({cfg.width}x{cfg.height}, mode {cfg.mode}).",
          "Quittez le jeu pour tout arrêter." if godot else "Lancez le stand. Ctrl+C pour arrêter.", flush=True)
    game, n, t_status, spent = None, 0, time.monotonic(), []
    try:
        if godot:
            game = subprocess.Popen([godot, "--path", str(STAND)])
        while not stop.is_set() and (game is None or game.poll() is None):
            wake.wait(0.004)
            wake.clear()
            with lock:
                img, t = latest
                latest[0] = None
            got = img is not None
            if got:
                a = time.perf_counter()
                eng.frame(img, t, bt.hint((cfg.width, cfg.height)) if bt else None)
                spent.append(time.perf_counter() - a)
                n += 1
                if bt and (eng.leaning_out or n % 3 == 0):
                    bt.submit(img, t)
            while sounds:
                eng.sound(sounds.pop(0))
            now = time.monotonic()
            eng.flush_shots(now)
            send(eng.aim_message(now))      # à chaque tour, pas seulement à chaque image : la visée affichée reste fluide
            while orders:
                m = orders.pop(0)
                eng.command(m)
                if m.get("cmd") in ("calib_finish", "mode", "screen", "sensitivity"):
                    cfg.save(path)
                if mic and m.get("cmd") == "learn":
                    mic.tape = []
                elif mic and mic.tape and m.get("cmd") in ("calib_finish", "calib_cancel"):
                    # Reste sur l'ordinateur : sert à comprendre une calibration qui se passe mal.
                    tape, mic.tape = np.concatenate(mic.tape), None
                    threading.Thread(target=save_sound, args=(CALIBRATION_SOUND, tape)).start()
            if now - t_status > 0.5:
                send({"type": "status", "mode": cfg.mode, "seen": eng.seen, "mic": eng.mic if mic else "", "speaker": speaker,
                      "wireless": bool(trigger.WIRELESS.search(eng.mic)), "sound_lost": mic.lost if mic else 0,
                      "learned": bool(eng.click.shape), "calibrated": list(cfg.calibrations),
                      "leant": any(c.get("leant") for c in cfg.calibrations.values()),
                      "fps": round(n / (now - t_status)), "compute_ms": round(1000 * sum(spent) / max(len(spent), 1), 1),
                      "body": {k: [round(c, 3) for c in v] for k, v in bt.points.items()} if bt else {}})
                n, t_status, spent = 0, now, []
        if stop.is_set():
            print("La caméra ne répond plus : le suivi est arrêté. Vérifiez-la, puis relancez.", flush=True)
    except KeyboardInterrupt:
        if game:
            game.terminate()
    finally:
        stop.set()
        cfg.save(path)
        if mic:
            mic.stop()
        if bt:
            bt.stop()
        for th in threads:
            th.join(1)
        rx.close()
        tx.close()
        cap.release()
    if game:
        game.wait()


def check(cfg):
    """Vérifie caméra, micro, réseau embarqué. Provoque les demandes d'autorisation du système."""
    from .live import open_camera
    ok = True
    try:
        cap = open_camera(cfg)
        t = [time.monotonic() for _ in range(40) if cap.read()[0]]
        cap.release()
        print(f"[ok] caméra {cfg.width}x{cfg.height}, {(len(t) - 1) / (t[-1] - t[0]):.0f} images/s")
    except SystemExit as e:
        ok = False
        print("[échec]", e)
    try:
        import sounddevice as sd

        from .trigger import choose
        found, speaker = choose(cfg)
        x = sd.rec(24000, samplerate=48000, channels=1, device=found["index"], blocking=True)
        if float(np.abs(x).max()) == 0:
            ok = False
            print("[échec] micro muet : autorisez le micro pour votre terminal (Réglages > Confidentialité > Micro)")
        else:
            print("[ok] micro :", found["name"])
        if speaker:
            print("[à changer] sortie son sans fil, préférez un casque filaire :" if speaker["wireless"] else "[ok] sortie son :", speaker["name"])
    except Exception as e:
        ok = False
        print("[échec] micro :", e)
    from .photo import MODEL, SIZE, session
    if MODEL.exists():
        s = session()
        x = np.zeros((1, 3, SIZE, SIZE), np.float32)
        s.run(None, {"image": x})
        a = time.perf_counter()
        for _ in range(30):
            s.run(None, {"image": x})
        print(f"[ok] mode photo sur {s.get_providers()[0]}, {(time.perf_counter() - a) / 30 * 1000:.1f} ms par image")
    else:
        ok = False
        print("[échec] modèle du mode photo absent")
    return ok


def support(cfg, path, video=None, seconds=20):
    """Mesure le pli de la planche et le champ de la caméra, puis les enregistre."""
    import cv2

    from .live import open_camera
    from .mount import measure
    if video:
        cap = cv2.VideoCapture(video)
        size = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH)), int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
        if not size[0]:
            raise SystemExit(f"Vidéo illisible : {video}")
        end = float("inf")
    else:
        cap = open_camera(cfg)
        size = cfg.width, cfg.height
        end = time.monotonic() + seconds
        print(f"Pendant {seconds} s, visez lentement tous les bords de l'écran, en avançant et en reculant un peu.")

    def images():
        while time.monotonic() < end:
            ok, img = cap.read()
            if not ok:
                return
            yield img

    try:
        fold, margin, fov, err, n = measure(images(), size)
    except ValueError as e:
        raise SystemExit(f"Mesure impossible : {e}")
    finally:
        cap.release()
    print(f"Pli {fold:.1f}°, marge {margin:.1f} mm, champ {fov:.1f}°, écart {err:.2f} px sur {n} images")
    if err > 1.5:
        raise SystemExit("Écart trop grand, rien n'est enregistré : vérifiez que la planche est rigide et imprimée à 100 %.")
    if cfg.calibrations and abs(fov - cfg.hfov_deg) > 0.5:
        cfg.calibrations = {}
        print("La calibration de l'écran dépendait de l'ancien champ : refaites-la dans le stand.")
    cfg.fold_deg, cfg.fold_margin_mm, cfg.hfov_deg = fold, margin, fov
    cfg.save(path)


def main(argv=None):
    p = argparse.ArgumentParser(prog="ripostecam")
    p.add_argument("commande", choices=["verifier", "support", "jouer", "live", "analyser"])
    p.add_argument("dossier", nargs="?", help="séance à analyser, ou vidéo pour support")
    p.add_argument("--config", default=str(DEFAULT))
    p.add_argument("--camera", type=int)
    p.add_argument("--fps", type=int)
    p.add_argument("--taille", help="résolution demandée, par exemple 1920x1080")
    p.add_argument("--champ", type=float, help="champ horizontal de la caméra, en degrés")
    p.add_argument("--mode", choices=["marqueurs", "photo", "auto"])
    p.add_argument("--sans-corps", action="store_true")
    p.add_argument("--stand", metavar="GODOT", help="jouer : ouvre aussi le stand avec ce programme Godot, et s'arrête quand on le quitte")
    a = p.parse_args(argv)
    cfg = Config.load(a.config)
    if a.taille:
        cfg.width, cfg.height = map(int, a.taille.split("x"))
    for k, v in (("camera", a.camera), ("fps", a.fps), ("hfov_deg", a.champ), ("mode", a.mode)):
        if v is not None:
            setattr(cfg, k, v)
    if a.commande == "verifier":
        sys.exit(0 if check(cfg) else 1)
    if a.commande == "support":
        return support(cfg, a.config, a.dossier)
    if a.commande == "jouer":
        return run(cfg, a.config, body=not a.sans_corps, godot=a.stand)
    from .live import analyse, record
    folder = a.dossier
    if a.commande == "live":
        folder = record(cfg)
        print("Séance enregistrée dans", folder)
    elif not folder:
        p.error("indiquez le dossier de la séance")
    print(json.dumps(analyse(folder, cfg, use_body=not a.sans_corps), indent=1, ensure_ascii=False))


if __name__ == "__main__":
    main()
