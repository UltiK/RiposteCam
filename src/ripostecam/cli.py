"""Commandes : ripostecam verifier | support | jouer | live | analyser"""
import argparse
import json
import os
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

import numpy as np

from .config import DEFAULT, Config

TO_GAME, FROM_GAME, TO_VIEW = ("127.0.0.1", 5005), ("127.0.0.1", 5006), ("127.0.0.1", 5007)
CALIBRATION_SOUND = Path("data/calibration/son.wav")
STAND = Path(__file__).parents[2] / "game"
RENDERS = {43: "simple", 44: "avance"}      # codes de sortie du jeu : à rouvrir avec cet autre rendu (session.gd, RELAUNCH)
TRIAL = 25                                  # s ; le rendu avancé qui s'arrête avant n'est pas supporté par cette machine


def launch(godot, render):
    """Ouvre le jeu. Le rendu simple est celui du projet."""
    extra = ["--rendering-method", "forward_plus"] if render == "avance" else []
    return subprocess.Popen([godot, "--path", str(STAND), *extra], env=os.environ | {"RIPOSTECAM": "1"})


def next_render(code, render, lasted):
    """Rendu avec lequel rouvrir le jeu, d'après son code de sortie ; None s'il est vraiment fini."""
    if code in RENDERS:
        return RENDERS[code]
    return "simple" if render == "avance" and code and lasted < TRIAL else None


def run(cfg, path, photo=True, body=True, godot=None):
    """Suivi en direct, envoyé au stand par UDP local. Avec godot, ouvre aussi le stand et s'arrête quand on le quitte."""
    from . import devices, trigger
    from .camera import Eye, adopt
    from .engine import Engine
    from .live import open_camera, save_sound
    from .preview import Preview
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
    source = open_camera(cfg)
    eng = Engine(cfg, send, photo=photo)
    # « wake » : une image, un tir ou un ordre du stand vient d'arriver. Le fil audio passe devant les calculs au bout de 1 ms au plus.
    sounds, orders, wake, stop = [], [], threading.Event(), threading.Event()
    sys.setswitchinterval(0.001)
    eye = Eye(cfg, source, wake)
    preview = Preview(lambda part: tx.sendto(part, TO_VIEW))

    def listen():
        while not stop.is_set():
            try:
                m = json.loads(rx.recv(65536))
            except (OSError, ValueError):
                continue
            if m.get("cmd") in ("bang", "case"):      # son joué par le stand : le micro doit le savoir tout de suite
                eng.command(m)
            elif m.get("cmd") == "watch":
                preview.ask()
            else:
                orders.append(m)
                wake.set()

    def shot(t):
        eng.shot(t)
        wake.set()

    listener = threading.Thread(target=listen, daemon=True)
    listener.start()
    mic = speaker = None

    def open_mic(fresh=False):
        """fresh : relit d'abord la liste des micros branchés."""
        nonlocal mic, speaker
        if mic:
            mic.stop()
            mic = None
        try:
            if fresh:
                trigger.refresh()
            found, speaker = trigger.choose(cfg)
            eng.use_mic(found["name"])
            new = trigger.Microphone(trigger.ClickDetector(eng.click, shot, eng.listening), sounds.append, found["index"])
            eng.on_click_model = new.set_model
            new.start()
            mic = new
        except Exception as e:
            print("Micro indisponible, aucun tir ne sera détecté :", e)
            return
        print("Micro :", found["name"])
        if trigger.WIRELESS.search(found["name"]):
            print("Micro sans fil : tirs en retard et son étouffé. Choisissez celui de l'ordinateur dans « Paramètres », « Périphériques ».")
        elif not eng.click.shape:
            print("Le son de vos tirs n'est pas encore appris avec ce micro : faites la calibration dans le stand.")

    open_mic()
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
    scanning = threading.Lock()

    def scan():
        """Liste des périphériques, demandée par le menu ; hors du fil principal, elle prend jusqu'à une seconde."""
        if not scanning.acquire(blocking=False):
            return

        def work():
            try:
                found = devices.scan()
                if found:
                    send({"type": "devices"} | found)
            except OSError:      # fermeture en cours
                pass
            finally:
                scanning.release()
        threading.Thread(target=work, daemon=True).start()

    def settle(m):
        """Choix d'un périphérique dans le menu. Vrai si l'ordre en était un."""
        cmd = m.get("cmd")
        if cmd == "devices":
            scan()
            return True
        if cmd == "camera":
            if not eye.opening and (eye.source is None or m["name"] != eye.source.name):
                cfg.camera_wanted = m["name"]
                eye.change(m["name"], devices.cameras())
        elif cmd == "rotation" and m["value"] in (0, 90, 180, 270):
            if eye.source and m["value"] != cfg.rotation:
                cfg.turn(int(m["value"]))
                eye.turn(cfg.rotation)
                eng.use_camera()
        elif cmd == "mic":
            cfg.microphone = m["name"] or None
            open_mic(fresh=True)
        else:
            return False
        cfg.save(path)
        return True

    print(f"Suivi actif ({cfg.width}x{cfg.height}, mode {cfg.mode}).",
          "Quittez le jeu pour tout arrêter." if godot else "Lancez le stand. Ctrl+C pour arrêter.", flush=True)
    game, n, t_status, spent, bodies, t_retry = None, 0, time.monotonic(), [], 0, 0.0
    try:
        if godot:
            game, t_game = launch(godot, cfg.render), time.monotonic()
        while not stop.is_set():
            if game and game.poll() is not None:
                again = next_render(game.returncode, cfg.render, time.monotonic() - t_game)
                if not again:
                    break
                if game.returncode not in RENDERS:
                    print("Le rendu avancé ne démarre pas sur cet ordinateur : retour au rendu simple.", flush=True)
                cfg.render = again
                cfg.save(path)
                game, t_game = launch(godot, again), time.monotonic()
            wake.wait(0.004)
            wake.clear()
            now = time.monotonic()
            if (source := eye.ready()):
                adopt(cfg, source)
                eng.use_camera()
                eye.start(source)
                cfg.save(path)
            elif eye.lost and not game:
                break
            elif eye.lost and not eye.opening and now - t_retry > 3:      # débranchée, ou iPhone emporté : on attend son retour
                t_retry = now
                name = eye.source.name if eye.source else cfg.camera_name or cfg.camera_wanted
                eye.problem = f"{name} ne répond plus"
                found = devices.cameras()
                if any(c["name"] == name for c in found):
                    eye.change(name, found)
            got = eye.take()
            if got:
                img, t = got
                if (img.shape[1], img.shape[0]) != (cfg.width, cfg.height):      # iPhone tourné en cours de route
                    cfg.fit(img.shape[1], img.shape[0])
                    eng.use_camera()
                a = time.perf_counter()
                eng.frame(img, t, bt.hint((cfg.width, cfg.height)) if bt else None)
                spent.append(time.perf_counter() - a)
                n += 1
                if bt and (eng.leaning_out or preview.wanted or n % 3 == 0):
                    bt.submit(img, t)
                if preview.due():
                    peak = getattr(mic, "peak", 0.0)
                    if mic:
                        mic.peak = 0.0
                    preview.submit(img, eng.view() | {"body": rounded(bt), "level": round(20 * float(np.log10(max(peak, 1e-5))), 1)})
            while sounds:
                eng.sound(sounds.pop(0))
            now = time.monotonic()
            eng.flush_shots(now)
            send(eng.aim_message(now))      # à chaque tour, pas seulement à chaque image : la visée affichée reste fluide
            while orders:
                m = orders.pop(0)
                if settle(m):
                    continue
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
                seen = bt.count if bt else 0
                send({"type": "status", "mode": cfg.mode, "seen": eng.seen, "mic": eng.mic if mic else "", "speaker": speaker,
                      "mic_wanted": cfg.microphone if isinstance(cfg.microphone, str) else "",
                      "camera": getattr(eye.source, "name", ""), "opening": eye.opening, "problem": eye.problem,
                      "size": [cfg.width, cfg.height], "rotation": cfg.rotation,
                      "wireless": bool(trigger.WIRELESS.search(eng.mic)), "sound_lost": mic.lost if mic else 0,
                      "learned": bool(eng.click.shape), "calibrated": list(cfg.calibrations),
                      "leant": any(c.get("leant") for c in cfg.calibrations.values()),
                      "fps": round(n / (now - t_status)), "compute_ms": round(1000 * sum(spent) / max(len(spent), 1), 1),
                      "body_fps": round((seen - bodies) / (now - t_status)), "body": rounded(bt)})
                n, t_status, spent, bodies = 0, now, [], seen
        if eye.lost and not game:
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
        preview.stop()
        listener.join(1)
        rx.close()
        eye.close()
        tx.close()
    if game:
        game.wait()


def rounded(bt):
    """Points du corps, abrégés pour l'envoi."""
    return {k: [round(c, 3) for c in v] for k, v in bt.points.items()} if bt else {}


def check(cfg):
    """Vérifie caméra, micro, réseau embarqué. Provoque les demandes d'autorisation du système."""
    from .live import open_camera
    ok = True
    try:
        cap = open_camera(cfg)
        for _ in range(20):      # le temps que la cadence s'établisse
            cap.read()
        t = [time.monotonic() for _ in range(90) if cap.read()[0]]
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
    if (cfg.calibrations or cfg.screens) and abs(fov - cfg.hfov_deg) > 0.5:
        cfg.calibrations, cfg.screens = {}, {}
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
    cfg.asked_camera = a.camera
    cfg.asked = {"hfov_deg": a.champ} if a.champ else {}
    if a.taille:
        cfg.asked_size = tuple(map(int, a.taille.split("x")))
    for k, v in (("fps", a.fps), ("mode", a.mode)):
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
