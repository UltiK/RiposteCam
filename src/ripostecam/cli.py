"""Commandes : ripostecam verifier | jouer | live | analyser"""
import argparse
import json
import socket
import sys
import threading
import time

from .config import DEFAULT, Config

TO_GAME, FROM_GAME = ("127.0.0.1", 5005), ("127.0.0.1", 5006)


def run(cfg, path, photo=True, body=True):
    """Suivi en direct, envoyé au stand par UDP local."""
    from .engine import Engine
    from .live import open_camera
    from .trigger import ClickDetector, Microphone
    tx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    rx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    rx.bind(FROM_GAME)
    rx.setblocking(False)
    send = lambda m: tx.sendto(json.dumps(m).encode(), TO_GAME)
    cap = open_camera(cfg)
    eng = Engine(cfg, send, photo=photo)
    lock, sounds, latest, new = threading.Lock(), [], [None, 0.0], threading.Event()
    stop = threading.Event()

    def grab():  # ne garde que la dernière image : aucune file d'attente, donc aucun retard accumulé
        while not stop.is_set():
            ok, img = cap.read()
            if not ok:
                stop.set()
                break
            with lock:
                latest[:] = [img, time.monotonic() - cfg.camera_delay_ms / 1000]
            new.set()

    threading.Thread(target=grab, daemon=True).start()
    mic = None
    try:
        mic = Microphone(ClickDetector(eng.click), sounds.append, cfg.microphone)
        eng.on_click_model = mic.set_model
        mic.start()
    except Exception as e:
        print("Micro indisponible, aucun tir ne sera détecté :", e)
    bt = None
    if body:
        try:
            from .body import BodyTracker
            bt = BodyTracker()
            bt.start()
        except Exception as e:
            print("Suivi du corps désactivé :", e)
    print(f"Suivi actif ({cfg.width}x{cfg.height}, mode {cfg.mode}). Lancez le stand. Ctrl+C pour arrêter.")
    n, t_status, spent = 0, time.monotonic(), []
    try:
        while not stop.is_set():
            got = new.wait(0.004)
            if got:
                new.clear()
                with lock:
                    img, t = latest
                a = time.perf_counter()
                eng.frame(img, t, bt.hint((cfg.width, cfg.height)) if bt else None)
                spent.append(time.perf_counter() - a)
                n += 1
                if bt and n % 3 == 0:
                    bt.submit(img)
            while sounds:
                eng.sound(sounds.pop(0))
            now = time.monotonic()
            eng.flush_shots(now)
            if got:
                send(eng.aim_message(now))
            try:
                while True:
                    m = json.loads(rx.recv(65536))
                    eng.command(m)
                    if m.get("cmd") in ("calib_finish", "mode", "screen"):
                        cfg.save(path)
            except (BlockingIOError, ValueError):
                pass
            if now - t_status > 0.5:
                send({"type": "status", "mode": cfg.mode, "seen": eng.seen, "mic": mic is not None,
                      "learned": bool(eng.click.template), "calibrated": list(cfg.calibrations),
                      "fps": round(n / (now - t_status)), "compute_ms": round(1000 * sum(spent) / max(len(spent), 1), 1),
                      "body": {k: [round(c, 3) for c in v] for k, v in bt.points.items()} if bt else {}})
                n, t_status, spent = 0, now, []
    except KeyboardInterrupt:
        pass
    finally:
        stop.set()
        cfg.save(path)
        if mic:
            mic.stop()
        if bt:
            bt.stop()
        time.sleep(0.1)
        cap.release()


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
        import numpy as np
        import sounddevice as sd
        x = sd.rec(24000, samplerate=48000, channels=1, device=cfg.microphone, blocking=True)
        if float(np.abs(x).max()) == 0:
            ok = False
            print("[échec] micro muet : autorisez le micro pour votre terminal (Réglages > Confidentialité > Micro)")
        else:
            print("[ok] micro")
    except Exception as e:
        ok = False
        print("[échec] micro :", e)
    from .photo import MODEL, SIZE, session
    if MODEL.exists():
        import numpy as np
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


def main(argv=None):
    p = argparse.ArgumentParser(prog="ripostecam")
    p.add_argument("commande", choices=["verifier", "jouer", "live", "analyser"])
    p.add_argument("dossier", nargs="?", help="séance à analyser")
    p.add_argument("--config", default=str(DEFAULT))
    p.add_argument("--camera", type=int)
    p.add_argument("--fps", type=int)
    p.add_argument("--taille", help="résolution demandée, par exemple 1920x1080")
    p.add_argument("--champ", type=float, help="champ horizontal de la caméra, en degrés")
    p.add_argument("--mode", choices=["marqueurs", "photo", "auto"])
    p.add_argument("--sans-corps", action="store_true")
    a = p.parse_args(argv)
    cfg = Config.load(a.config)
    if a.taille:
        cfg.width, cfg.height = map(int, a.taille.split("x"))
    for k, v in (("camera", a.camera), ("fps", a.fps), ("hfov_deg", a.champ), ("mode", a.mode)):
        if v is not None:
            setattr(cfg, k, v)
    if a.commande == "verifier":
        sys.exit(0 if check(cfg) else 1)
    if a.commande == "jouer":
        return run(cfg, a.config, body=not a.sans_corps)
    from .live import analyse, record
    folder = a.dossier
    if a.commande == "live":
        folder = record(cfg)
        print("Séance enregistrée dans", folder)
    elif not folder:
        p.error("indiquez le dossier de la séance")
    print(json.dumps(analyse(folder, cfg, use_body=not a.sans_corps), indent=1, ensure_ascii=False))
    if cfg.click:
        cfg.save(a.config)


if __name__ == "__main__":
    main()
