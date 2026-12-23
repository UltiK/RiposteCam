#!/bin/sh
# À double-cliquer sur Mac : cherche une mise à jour, prépare le jeu s'il a changé, puis ouvre le suivi et le jeu. Quitter le jeu
# arrête tout. Grâce aux accolades, ce fichier est lu en entier avant d'agir : la mise à jour peut donc le remplacer.
{
cd "$(dirname "$0")" || exit 1
GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}

stop() {
	printf '\n%s\n' "$1"
	exit 1
}

[ -x .venv/bin/ripostecam ] || stop "RiposteCam n'est pas encore installé : suivez la partie « Installation » du fichier README.md."
[ -x "$GODOT" ] || stop "Godot est introuvable : il doit se trouver dans le dossier Applications."

echo "Recherche d'une mise à jour..."
before=$(git rev-parse HEAD)
if ! curl -sI -m 5 -o /dev/null https://github.com; then
	echo "Pas d'accès à Internet : la version déjà installée va s'ouvrir."
elif ! git pull --quiet --ff-only; then
	printf '\nLa mise à jour a échoué, voir le message ci-dessus.\nAppuyez sur Entrée pour ouvrir la version déjà installée. '
	read -r _
elif [ "$(git rev-parse HEAD)" != "$before" ]; then
	echo "Nouveautés :"
	git --no-pager log --reverse --no-merges --format='- %s' "$before.."
	git diff --quiet "$before" -- RiposteCam.command || exec ./RiposteCam.command
fi

if ! cmp -s pyproject.toml .venv/pyproject.toml; then
	echo "Installation des composants du suivi..."
	.venv/bin/pip install --quiet --disable-pip-version-check -e ".[body]" && cp pyproject.toml .venv/
fi

version=$(git rev-parse HEAD)
if [ "$(cat game/.godot/version 2>/dev/null)" != "$version" ]; then
	echo "Préparation du jeu, moins d'une minute..."
	mkdir -p data
	if "$GODOT" --headless --path game --import > data/preparation.log 2>&1; then
		echo "$version" > game/.godot/version
	else
		tail -5 data/preparation.log
	fi
fi

echo "Ouverture du suivi, puis du jeu..."
.venv/bin/ripostecam jouer --stand "$GODOT" || stop "Le lancement a échoué, voir le message ci-dessus."
printf '\nTout est arrêté. Vous pouvez fermer cette fenêtre.\n'
exit
}
