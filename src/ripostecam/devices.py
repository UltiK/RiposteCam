"""Caméras et micros branchés, retrouvés par leur nom : leur numéro change dès qu'on branche ou débranche quelque chose.

« python -m ripostecam.devices » les affiche en JSON. Le suivi passe par ce programme à part, car celui qui écoute déjà un micro
ne voit pas ceux qu'on branche ensuite.
"""
import json
import subprocess
import sys


def clean(name):
    """Espaces simples : macOS met des espaces insécables dans ses noms."""
    return " ".join(str(name).split())


def named(found):
    """[(numéro, nom)] -> [{index, name}], avec un rang pour deux appareils du même nom."""
    out, seen = [], {}
    for index, name in found:
        name = clean(name)
        seen[name] = seen.get(name, 0) + 1
        out.append({"index": index, "name": name if seen[name] == 1 else f"{name} ({seen[name]})"})
    return out


def cameras():
    """Dans l'ordre d'OpenCV. À appeler depuis le fil principal : macOS n'y signale qu'à lui ce qui vient d'être branché.

    Sans le module qui donne les noms : trois numéros, marqués « unnamed ».
    """
    try:
        import cv2
        from cv2_enumerate_cameras import enumerate_cameras
        api = {"darwin": cv2.CAP_AVFOUNDATION, "win32": cv2.CAP_MSMF}.get(sys.platform, cv2.CAP_V4L2)
        return named((c.index - api if c.index >= api else c.index, c.name) for c in enumerate_cameras(api))
    except Exception:
        return [{"index": i, "name": f"Caméra {i}", "unnamed": True} for i in range(3)]


def microphones():
    """Ceux du système de son par défaut : Windows présente chaque micro une fois par système."""
    import sounddevice as sd
    found, default = list(sd.query_devices()), sd.default.device[0]
    api = found[default]["hostapi"] if default >= 0 else None
    return named((i, d["name"]) for i, d in enumerate(found) if d["max_input_channels"] and api in (None, d["hostapi"]))


def listing():
    out = {"cameras": [c["name"] for c in cameras()], "mics": []}
    try:
        out["mics"] = [m["name"] for m in microphones()]
    except Exception:      # aucun son sur cet ordinateur
        pass
    return out


def scan():
    """La même liste, vue par un programme neuf ; None s'il échoue."""
    try:
        r = subprocess.run([sys.executable, "-m", "ripostecam.devices"], capture_output=True, timeout=15)
        return json.loads(r.stdout.decode().strip().splitlines()[-1])
    except (OSError, subprocess.SubprocessError, ValueError, IndexError):
        return None


if __name__ == "__main__":
    print(json.dumps(listing()))
