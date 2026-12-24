# RiposteCam

Simulateur d'entraînement local. Une caméra suit l'arme d'airsoft (KWA M9 Tactical), un micro détecte le tir à sec,
un stand Godot affiche les exercices. Aucune image et aucun son ne quittent l'ordinateur : Internet ne sert qu'à recevoir les
mises à jour et, au premier lancement, le modèle de suivi du corps.

**Sécurité : ni bille ni gaz pendant les séances. Vérifiez que l'arme est vide avant chaque utilisation.**

## Installation (macOS ou PC)

```bash
python3 -m venv .venv && source .venv/bin/activate && pip install -e ".[body]"
```

Installez aussi [Godot 4.4](https://godotengine.org/download). Sur un PC Nvidia, remplacez `onnxruntime` par
`onnxruntime-gpu` pour utiliser la carte graphique.

## Lancer RiposteCam

Sur Mac, double-cliquez sur **`RiposteCam.command`**, dans le dossier de RiposteCam. Il cherche une mise à jour, prépare le jeu s'il
a changé, puis ouvre le suivi et le jeu. Quitter le jeu arrête tout.

- Pour l'avoir sous la main, glissez-le dans le Dock, à droite, près de la corbeille.
- Sans Internet, la version déjà installée s'ouvre.
- Si quelque chose bloque, la fenêtre du Terminal dit quoi et reste ouverte.

Pour tout faire à la main, préparez d'abord les fichiers du stand, après l'installation puis après chaque mise à jour (`git pull`).
Sans cela, il ne démarre pas :

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path game --import
```

Lancez ensuite le suivi (`ripostecam jouer`, une fois `.venv` activé), puis le stand dans une autre fenêtre :

```bash
/Applications/Godot.app/Contents/MacOS/Godot --path game
```

Dans le menu, renseignez la largeur visible de l'écran et votre distance, puis faites la calibration.
Sans suivi lancé, la souris remplace l'arme.

## Commandes

| Commande | Rôle |
|---|---|
| `ripostecam verifier` | Teste caméra, micro et réseau embarqué ; déclenche les demandes d'autorisation |
| `ripostecam support` | Mesure le champ de la caméra et le pli de la planche. À faire une fois par caméra, avant la calibration ; accepte aussi une vidéo filmée par la même caméra |
| `ripostecam live` | Séance guidée de 2 min 20 : enregistre image et son, puis les analyse |
| `ripostecam analyser <dossier>` | Relance l'analyse d'une séance |
| `ripostecam jouer` | Lance le suivi, à garder ouvert pendant que le stand tourne |

Options utiles : `--camera 1`, `--taille 1920x1080`, `--fps 60`, `--champ 78` (champ horizontal de la webcam),
`--mode marqueurs|photo|auto`, `--stand <programme Godot>` (`jouer` ouvre aussi le stand et s'arrête avec lui).

Pendant un exercice, la touche **L** allume ou éteint un point laser à l'endroit visé. Le réglage est conservé, et le bilan
indique les séances faites avec le laser.

## Deux modes de suivi

- **Marqueurs** : planche `docs/marqueurs-a4.pdf` montée comme sur `docs/montage-marqueurs.png`. Le plus précis. Le carton peut
  s'ouvrir ou se refermer de quelques degrés avec le temps : le suivi s'y adapte seul.
- **Photo** : sans rien sur l'arme. Réseau entraîné sur un modèle 3D texturé avec les photos de l'arme.
- **Auto** : marqueurs s'ils sont visibles ; la photo ne prend le relais que si sa calibration est bonne (moins de 5 cm d'erreur).

## Calibration

Mettez-vous à votre place de tir, au calme. Cinq tirs à sec apprennent le son de l'arme, puis neuf tirs sur cibles règlent la visée
et complètent l'apprentissage du son. L'écran indique si la caméra voit l'arme et pourquoi un bruit est écarté. Un tir ne compte que si
la caméra voit l'arme : vous pouvez la prendre en main sans rien fausser.

- Le programme prend le micro de l'ordinateur, même si un casque sans fil est connecté : loin de l'arme, son micro étouffe le
  claquement et le transmet en retard. Pour en choisir un autre, mettez son numéro dans `microphone`, dans `config.json`.
- Chaque micro garde son propre apprentissage.
- Des tirs ne passent pas : mettez « Sensibilité du micro » sur Haute. Des bruits passent pour des tirs : sur Basse.
- « Vue 2D » montre chaque tir reconnu et chaque bruit écarté, avec la raison.
- Le son de la dernière calibration reste sur l'ordinateur, dans `data/calibration/son.wav`.

## Du clic à la détonation

Une pression s'entend en deux temps : le déclic de la gâchette, puis le chien, plus fort. Le tir est reconnu à son niveau, à son
attaque et à son timbre.

1. Environ 5 ms après un claquement net, le suivi annonce le tir ; le stand joue la détonation aussitôt, sans attendre l'image
   suivante, puis affiche une flamme et un peu de fumée là où l'arme vise. Si le claquement est seulement plausible (vous avez reculé, l'arme est tournée), il attend 34 ms de vérifier que le
   son s'éteint comme un choc. Quand l'arme ne vise pas l'écran, seul un claquement net compte.
2. L'impact suit 30 à 60 ms plus tard, dès qu'une image de la caméra montre où l'arme pointait à l'instant du tir. Une caméra à
   60 images/s réduit ce délai.

## Séances live

Chaque séance est dans `data/seances/<date>/`, ignoré par git : `video.mp4`, `son.wav`, `rapport.json` et
`vue2d.mp4`, qui ne montre que le point visé par le canon et les tirs.

## Lieux

Décision et Attaque au couteau se jouent dans un sous-sol, un parking la nuit, une ruelle la nuit ou une gare le jour. Le lieu se
choisit juste avant de commencer et il est gardé pour la fois suivante.

- Le parking, la ruelle et la gare sont de vraies photos panoramiques plaquées sur le relief de la scène : les personnages
  passent derrière les piliers et font de l'ombre au sol, les balles perdues marquent les murs. Chaque lieu a son écho.
- Dans la ruelle et la gare, des passants marchent, attendent, téléphonent ou discutent derrière la personne à juger. Aux détonations,
  ils sursautent, puis s'enfuient ou s'accroupissent. Un tir perdu qui touche l'un d'eux compte comme une faute.
- La nuit, la touche **T** allume ou éteint une lampe torche fixée sous le canon. Elle éclaire là où l'arme vise et s'éteint quand
  la caméra ne voit plus l'arme.
- Dans ces trois lieux, le champ est d'au moins 30° de haut pour que la photo reste nette. Sur un petit écran, les personnes
  paraissent donc plus loin qu'en vrai.

## Décision en 3D

Douze manches, une personne à la fois : elle sort une arme, sort un téléphone ou lève les mains, parfois après une hésitation.

- Le sous-sol est à l'échelle réelle vue de votre place : renseignez la largeur de l'écran et votre distance dans le menu.
  Sur un petit écran, les personnes sont donc loin (16 à 24 m pour 31,6 cm à 1,50 m).
- La réaction part de l'instant où l'arme dépasse du corps. Un tir avant est compté « anticipé ».
- Son tir est prévu 1,5 à 2,2 s après avoir montré l'arme. Chaque impact le retarde, voir « Impacts et réactions ».
- Un tir plus de 0,5 s après la chute est compté « de trop ».
- Avec des haut-parleurs, le micro ignore 0,2 s après chaque détonation et devient plus exigeant pendant que la douille tinte. Un
  casque filaire évite cette coupure : réglez « Son du jeu » sur Casque. Évitez le sans-fil : il ajoute 150 à 250 ms de retard au son.
- Origine et licences des personnages et des sons : `game/assets/CREDITS.md`.

## Attaque au couteau

Arme au holster ou canon baissé : l'attaque ne part que si l'arme est hors de l'écran depuis un moment. Sept agresseurs sortent un
couteau et courent vers vous ; deux ou trois passants lèvent les mains ou sortent un téléphone.

| Niveau | Premier départ | Couteau montré avant la course | Course | Impacts au thorax | Temps pour réagir |
|---|---|---|---|---|---|
| Découverte | 14 m | 1 s, levé à hauteur d'épaule | lente | 1 | 4 à 6 s |
| Entraînement | 13 m | 0,4 s | réelle, 5 à 6,5 m/s | 1 ou 2 | 2 à 3 s |
| Réel | 10 m | 0 s | réelle | 1 à 3 | 1 à 2 s |

- Le départ avance de 1 m après un succès et recule de 1 m après un contact. Le niveau est gardé d'une séance à l'autre.
- Le bilan donne le temps pour remettre l'arme en ligne, le premier impact, l'arrêt et le départ le plus court réussi. Il conseille le
  niveau suivant dès 5 attaques arrêtées sur 7 sans tir à tort, le précédent en dessous de 2.
- Sur un petit écran le champ est élargi à 38° pour garder l'agresseur dans l'image : il paraît donc plus loin qu'en vrai.

## Impacts et réactions

La réaction dépend de l'endroit touché, dans les deux exercices en 3D :

| Endroit touché | Effet |
|---|---|
| Tête | Arrêt immédiat |
| Thorax | Arrêt après 1 à 3 impacts, sans que vous sachiez combien ; au couteau, le niveau fixe le maximum |
| Ventre | Plié en deux ; compte pour un demi-impact |
| Bassin | Tombe à genoux ; compte pour un demi-impact. Arrête un agresseur au couteau |
| Main ou avant-bras qui tient l'arme | Lâche son arme : désarmé |
| Haut du bras armé | Lâche son arme une fois sur deux |
| Jambe | Boite ; à genoux au deuxième impact, ce qui arrête un agresseur au couteau |

- Un tir qui traverse un bras devant le tronc ou la tête compte pour ce qui est derrière.
- À genoux avec une arme à feu, la personne peut encore tirer.
- La chute est calculée : elle dépend de la posture, de l'élan et de l'endroit touché.
- « Traces de sang », dans le menu : une brume brève à l'impact, puis une tache qui s'étend sur le vêtement et déborde de la main portée à
  la blessure. Si la balle traverse un bras, les deux endroits sont marqués. Sur Non, un simple point sombre et de la poussière.

## Développement

- Tests : `pip install -e ".[dev]"` puis `python -m pytest -s`
- Tests du stand : `godot --headless --path game --script tests.gd`
- Séance jouée par un tireur automatique (environ 50 s) : `godot --path game res://essais/seances.tscn -- decision` (ou `assaut`), suivi au
  besoin de `zones` (chaque endroit du corps tour à tour), d'un lieu (`parking`) et d'un niveau (`decouverte` ; `reel` par défaut)
- Capture d'un écran : `godot --path game -- --ecran=preparation --exercice=assaut --niveau=reel --capture=sortie.png:3` ; pour un bilan,
  `--ecran=debrief --seance=fichier.json`
- Vue d'un lieu avec des personnages : `godot --path game res://essais/lieu.tscn -- sortie.png parking torche=.6,.4 male_adult_05:arme:.5:6`
  (avec les passants de la ruelle ou de la gare après 3 s : `foule=1:3`)
- Planche d'images d'un geste ou d'une chute : `godot --path game res://essais/planche.tscn -- sortie.png male_adult_05:arme:0:.6:.2:thorax@.9:0`
- Stand sans caméra : `python tools/fake_tracker.py`
- Latence écran + caméra : `python tools/measure_latency.py --camera 0 --fps 60`
- Mode photo, dans `tools/photo_mode/` : `prepare.py`, `backgrounds.py` et `real_guns.py` (vraies photos Open Images),
  `render.js`, `train.py`, puis `evaluate.py`, `false_alarms.py` et `recall.py` pour les mesures. Demande les photos
  `droite.jpg`, `gauche.jpg` et `face.jpg` dans `data/photos/`, non versionnées.
