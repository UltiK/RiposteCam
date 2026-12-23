"""RiposteCam.command dans un dépôt d'essai : Godot, pip, curl et le suivi sont remplacés par des programmes qui notent leur appel."""
import os
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

NAME = "RiposteCam.command"
SOURCE = Path(__file__).parents[1] / NAME
pytestmark = pytest.mark.skipif(sys.platform == "win32", reason="lanceur pour Mac")


class Mac:
    def __init__(self, tmp):
        self.remote, self.home, self.bin, self.calls = tmp / "github", tmp / "Mon dossier", tmp / "bin", tmp / "appels"
        self.env = {**os.environ, "PATH": f"{self.bin}:{os.environ['PATH']}", "GODOT": str(self.bin / "Godot"), "APPELS": str(self.calls),
                    "GIT_CONFIG_GLOBAL": "/dev/null", **{f"GIT_{w}_{k}": "essai" for w in ("AUTHOR", "COMMITTER") for k in ("NAME", "EMAIL")}}
        (self.remote / "game").mkdir(parents=True)
        self.git(self.remote, "init", "-q", "-b", "main")
        shutil.copy(SOURCE, self.remote)
        (self.remote / ".gitignore").write_text(".venv/\n.godot/\ndata/\n")
        (self.remote / "pyproject.toml").write_text("un\n")
        self.publish("Départ", {"game/a.gd": "1"})
        self.git(tmp, "clone", "-q", self.remote, self.home)
        for f in ("curl", "Godot"):
            self.program(self.bin / f)
        for f in ("pip", "ripostecam"):
            self.program(self.home / ".venv/bin" / f)

    def git(self, where, *args):
        subprocess.run(["git", "-C", where, *args], check=True, env=self.env)

    def program(self, path, then="exit 0"):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(f'#!/bin/sh\necho "{path.name} $*" >> "$APPELS"\ncase "$*" in *--import*) mkdir -p game/.godot;; esac\n{then}\n')
        path.chmod(0o755)

    def publish(self, title, files):
        for f, text in files.items():
            (self.remote / f).write_text(text)
        self.git(self.remote, "add", "-A")
        self.git(self.remote, "commit", "-q", "-m", title)

    def open(self):
        """Double-clic : (code, texte affiché, programmes appelés à part curl)."""
        self.calls.write_text("")
        r = subprocess.run([self.home / NAME], input="\n", cwd="/", env=self.env, text=True, timeout=20,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        return r.returncode, r.stdout, [c.split()[0] + ("*" if "--import" in c else "") for c in self.calls.read_text().splitlines()
                                        if not c.startswith("curl")]


@pytest.fixture
def mac(tmp_path):
    return Mac(tmp_path)


def test_installe_prepare_puis_ouvre_directement(mac):
    code, text, calls = mac.open()
    assert code == 0 and calls == ["pip", "Godot*", "ripostecam"] and "Nouveautés" not in text
    assert f"jouer --stand {mac.bin / 'Godot'}" in mac.calls.read_text()
    assert mac.open()[2] == ["ripostecam"]      # rien de neuf : ni installation ni préparation


def test_mise_a_jour(mac):
    mac.open()
    mac.publish("Un nouveau lieu", {"game/a.gd": "2"})
    code, text, calls = mac.open()
    assert code == 0 and "- Un nouveau lieu" in text and calls == ["Godot*", "ripostecam"]
    assert (mac.home / "game/a.gd").read_text() == "2"
    new = SOURCE.read_text().replace("Ouverture du suivi", "Nouveau lanceur")
    mac.publish("Lanceur et composants", {NAME: new, "pyproject.toml": "deux\n"})
    code, text, calls = mac.open()              # la suite est déjà faite par le nouveau lanceur
    assert code == 0 and text.count("Recherche d'une mise à jour") == 2 and "Nouveau lanceur" in text
    assert calls == ["pip", "Godot*", "ripostecam"]


def test_sans_internet(mac):
    mac.open()
    mac.publish("Pas encore reçu", {"game/a.gd": "2"})
    mac.program(mac.bin / "curl", "exit 6")
    code, text, calls = mac.open()
    assert code == 0 and "Pas d'accès à Internet" in text and calls == ["ripostecam"]


def test_mise_a_jour_impossible(mac):
    """Un fichier modifié sur place : rien n'est écrasé, la version installée s'ouvre."""
    mac.open()
    (mac.home / "game/a.gd").write_text("à moi")
    mac.publish("Conflit", {"game/a.gd": "2"})
    code, text, calls = mac.open()
    assert code == 0 and "La mise à jour a échoué" in text and "game/a.gd" in text and calls == ["ripostecam"]
    assert (mac.home / "game/a.gd").read_text() == "à moi"


def test_echecs_annonces(mac):
    mac.program(mac.bin / "Godot", "echo panne; exit 3")
    code, text, calls = mac.open()
    assert code == 0 and "panne" in text and mac.open()[2] == ["Godot*", "ripostecam"]      # préparation refaite la fois suivante
    mac.program(mac.home / ".venv/bin/ripostecam", "echo Caméra inaccessible; exit 1")
    code, text, _ = mac.open()
    assert code == 1 and "Caméra inaccessible" in text and "Le lancement a échoué" in text and "Tout est arrêté" not in text
    (mac.bin / "Godot").unlink()
    assert mac.open()[0] == 1 and "Godot est introuvable" in mac.open()[1]
    shutil.rmtree(mac.home / ".venv")
    code, text, calls = mac.open()
    assert code == 1 and "pas encore installé" in text and calls == []
