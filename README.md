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

L'accueil a trois lignes, à choisir à la souris ou au clavier (flèches, Entrée). Échap ramène à l'accueil :

- **S'entraîner** : la liste des huit exercices, avec une image et une description de chacun.
- **Calibration** : l'état de la caméra, du micro et du suivi, la calibration et le débogage du suivi. Une pastille rouge sur l'accueil signale
  un problème.
- **Paramètres** : périphériques (caméra, micro et sortie son, voir plus bas), écran et place de tir, suivi, son, exercices. Renseignez d'abord la
  largeur visible de l'écran et votre distance, puis faites la calibration.
- **Rendu des images** (Paramètres, Écran et place) : « Simple » est celui de toujours, le plus rapide. « Avancé » ajoute des ombres plus
  douces, des creux plus marqués, une peau moins mate et un halo autour des lumières ; le jeu se ferme puis se rouvre. S'il ne démarre pas sur
  votre ordinateur, le simple revient tout seul. Il peut retarder l'image de quelques millisecondes : comparez vos tirs, et gardez le simple
  si l'impact vous semble en retard.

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

Pendant un exercice, la touche **B** ouvre la fenêtre de débogage, et la touche **L** allume ou éteint un point laser à l'endroit visé. Le réglage est conservé, et le bilan
indique les séances faites avec le laser.

## Deux modes de suivi

- **Marqueurs** : planche `docs/marqueurs-a4.pdf` montée comme sur `docs/montage-marqueurs.png`. Le plus précis. Le carton peut
  s'ouvrir ou se refermer de quelques degrés avec le temps : le suivi s'y adapte seul.
- **Photo** : sans rien sur l'arme. Réseau entraîné sur un modèle 3D texturé avec les photos de l'arme.
- **Auto** : marqueurs s'ils sont visibles ; la photo ne prend le relais que si sa calibration est bonne (moins de 5 cm d'erreur).

## Calibration

Mettez-vous à votre place de tir, au calme. Cinq tirs à sec apprennent le son de l'arme, puis neuf tirs sur cibles règlent la visée
et complètent l'apprentissage du son. Six autres se tirent penché, trois à gauche et trois à droite, comme derrière un abri : l'arme s'incline
et se décale, ce que des tirs droits ne règlent pas (en simulation, 15 à 20 mm d'erreur penché à gauche sans eux, 4 mm avec). Un tir est
refusé si l'arme ne s'est pas décalée d'au moins 15 cm. L'écran indique si la caméra voit l'arme et pourquoi un bruit est écarté. Un tir ne compte que si
la caméra voit l'arme : vous pouvez la prendre en main sans rien fausser.

- Le programme prend le micro de l'ordinateur, même si un casque sans fil est connecté : loin de l'arme, son micro étouffe le
  claquement et le transmet en retard. Pour en choisir un autre : Paramètres, Périphériques.
- Chaque micro garde son propre apprentissage.
- Des tirs ne passent pas : mettez « Sensibilité du micro », dans Paramètres, sur Haute. Des bruits passent pour des tirs : sur Basse.
- « Débogage du suivi », dans Calibration, montre chaque tir reconnu et chaque bruit écarté, avec la raison.
- Le son de la dernière calibration reste sur l'ordinateur, dans `data/calibration/son.wav`.

## Périphériques

Dans Paramètres, la page Périphériques montre ce que voit la caméra et liste les appareils branchés ; la liste se met à jour seule toutes les 3 s. Un changement
prend effet aussitôt, sans relancer, et le choix est gardé. Un appareil absent au lancement est remplacé par un autre. Une caméra débranchée en
jouant reprend à son retour, ou choisissez-en une autre ; un micro débranché est à choisir de nouveau.

- **Un iPhone comme caméra** (Mac) : couchez-le, bien calé, branché en USB. En 1080p, il donne jusqu'à 60 images/s, la webcam d'un MacBook 30 ;
  `ripostecam verifier` et la page Périphériques affichent la cadence réelle.
  Coupez « Cadre centré », dans le menu Vidéo de macOS : il recadre l'image et fausse la visée.
- **Image de la caméra** : si la tête n'est pas en haut, tournez l'image. La calibration tourne avec elle.
- **Chaque caméra garde** son champ, son sens et sa calibration. Pour une nouvelle caméra, choisissez-la, quittez, lancez
  `ripostecam support`, puis calibrez.
- **Micro** : la barre montre son niveau. Chaque micro garde l'apprentissage du son de vos tirs.

## Débogage

- **Débogage du suivi**, dans Calibration : l'image de la caméra avec les marqueurs lus (vert), le canon (rouge) et le corps (bleu) ;
  pour l'arme, le point visé, la distance, la place et l'inclinaison ; pour le tireur, s'il est droit, penché ou accroupi, de combien, et l'inclinaison des
  épaules. Tenez-vous droit une seconde pour fixer le zéro ; Espace le reprend et efface les tirs.
- **Touche B**, pendant un exercice : les mêmes mesures dans une petite fenêtre. Dans Abri, c'est la mesure dont se sert l'exercice.
- Ces images passent du suivi au jeu sans quitter l'ordinateur, et seulement quand un de ces écrans est ouvert.

## Du clic à la détonation

Une pression s'entend en deux temps : le déclic de la gâchette, puis le chien, plus fort. Le tir est reconnu à son niveau, à son
attaque et à son timbre.

1. Environ 5 ms après un claquement net, le suivi annonce le tir ; le stand joue la détonation aussitôt, sans attendre l'image
   suivante, puis affiche une flamme et un peu de fumée là où l'arme vise. Si le claquement est seulement plausible (vous avez reculé,
   l'arme est tournée), il attend 34 ms de vérifier que le son s'éteint comme un choc. Quand l'arme ne vise pas l'écran, seul un
   claquement net compte.
2. L'impact suit 30 à 60 ms plus tard, dès qu'une image de la caméra montre où l'arme pointait à l'instant du tir. Une caméra à
   60 images/s réduit ce délai.

## Séances live

Chaque séance est dans `data/seances/<date>/`, ignoré par git : `video.mp4`, `son.wav`, `rapport.json` et
`vue2d.mp4`, qui ne montre que le point visé par le canon et les tirs.

## Tir chronométré

L'exercice classique du stand, sur une cible IPSC de carton (45,7 × 76,2 cm, zones A, C et D) : une consigne, l'arme à l'étui, un bip, et
le chronomètre compte jusqu'au dernier tir. La cible est à sa taille réelle vue de votre place, à 5, 7, 10, 15 ou 25 m. Si elle est plus
haute que l'écran, la vue s'élargit et la cible paraît plus loin : l'écran de préparation le dit.

Déroulement, avec les ordres d'une épreuve IPSC : la consigne, « Chargez et tenez-vous prêt », « Êtes-vous prêt ? », « Attention », puis le
bip, 1 à 4 s plus tard. Un instructeur les dit à voix haute ; « Voix de l'instructeur », dans Paramètres, propose deux
hommes, deux femmes ou le silence : chaque choix se fait entendre aussitôt. Sur haut-parleurs, le micro n'écoute pas pendant qu'il parle : ses « t » passeraient pour des tirs. L'arme doit être hors de l'écran : si elle
y paraît ou tire avant le bip, c'est un faux départ et le passage recommence. Après les tirs, vous voyez la cible de près, chaque impact
numéroté, puis les trous sont bouchés.

| Consigne | Tirs |
|---|---|
| 2 tête, 2 torse | 4 |
| 5 torse | 5 |
| 2 tirs | 2, où vous voulez |
| 2 torse, 1 tête | 3 (« Mozambique ») |
| 2 torse, rechargez, 2 torse | 4, seulement si les cartouches sont comptées |

- Points, barème IPSC du 9 mm : A 5, C 3, D 1. Une balle qui touche la ligne prend la meilleure zone. Impact manquant, tir de trop ou
  rechargement oublié : −10. Un tir que la caméra n'a pas vu ne rapporte ni n'ôte rien.
- Facteur : points divisés par le temps du dernier tir. Le meilleur est gardé pour chaque consigne et chaque distance, si le passage est
  sans faute et sans laser.
- **Barricade** (« Obstacle », avant l'exercice) : un panneau de bois percé, à un mètre devant vous. Au départ, vous êtes droit, à couvert. Au
  bip, mettez-vous à l'ouverture demandée, entourée d'orange : debout, genoux fléchis ou accroupi. La vue suit votre tête ; le plan, à
  gauche, montre où passe votre ligne de visée.
  - Avant le premier passage, le jeu vous demande de vous accroupir et mesure de combien votre tête descend : votre position la plus basse
    correspond toujours à l'ouverture la plus basse. La caméra doit encore voir la tête et l'arme ; sinon, reculez ou inclinez-la.
  - Votre hauteur debout se prend à votre place de tir. Si vous vous approchez du clavier, le jeu attend que vous y reveniez. Pour ne pas
    bouger, un tir vers l'écran passe au résultat suivant.
  - Bouger avant le bip est un faux départ. Un tir dans le bois est un impact manquant ; tirer par une autre ouverture coûte dix points.
  - Chaque ouverture a son record, et le bilan donne le temps du premier tir pour chaque posture.
  - Sans suivi de la tête, les flèches (ou ZQSD) déplacent la vue.
- Plus la cible est loin, plus l'erreur du suivi compte : 3 mm sur un écran vu à 80 cm font 3 cm sur une cible à 7 m, mais 9 cm à 25 m,
  plus que la demi-largeur de la zone A. Sur un ordinateur portable, restez entre 5 et 10 m.
- La planche de marqueurs ne rentre pas dans un étui ordinaire : partez alors canon baissé, hors de l'écran. Le jeu ne fait pas la
  différence, mais le premier tir vient plus vite qu'en dégainant.
- Le temps part de l'instant où le bip sort des haut-parleurs. Le bruit de l'arme qui quitte l'étui ne compte pas comme un tir.
- Deux tirs trop rapprochés n'en font qu'un. Sur haut-parleurs, le micro est sourd 0,2 s après chaque détonation ; au casque filaire, avec
  « Son du jeu » sur Casque, il suffit de 0,15 s entre deux tirs.

## Cartouches

« Cartouches », dans Paramètres et avant le tir chronométré, fait compter celles du chargeur de 15 du M9 dans tous les exercices en 3D ;
Survie les compte toujours. Chargeur vide, la détente claque sans effet.

- Pour recharger, quand vous voulez, changez vraiment de chargeur, arme penchée sur le côté d'au moins 30° et marqueurs face à la caméra.
  Le chargeur du jeu est plein dès que le vôtre claque en place, ou, s'il n'a pas claqué, quand l'arme se redresse. À la souris, clic
  droit ou R.
- Arme penchée, aucun bruit ne compte comme un tir : ni le retrait du chargeur, ni l'insertion, ni un tir que vous feriez ainsi.
- Se pencher derrière un abri incline aussi l'arme : ce que penchent vos épaules est retiré, et ne compte pas comme un rechargement.
- Baisser l'arme, la ranger ou viser à côté ne recharge pas. Seul secours, si la caméra a manqué le geste : chargeur vide, ou quand la
  consigne demande de recharger, sortez l'arme de l'écran une demi-seconde ; le rechargement dure alors un peu plus d'une seconde.
- Le geste passe inaperçu si les marqueurs sortent de l'image, ou si le canon est tourné de profil sans que l'arme soit penchée.
- En mode photo, sans marqueurs, il n'est pas reconnu : reste le secours.
- Au tir chronométré, le chargeur sert d'un passage à l'autre et peut se vider en plein exercice. Le temps entre le dernier tir d'avant et
  le premier d'après est donné à part.

## Lieux

Décision, Attaque au couteau et Mode immersif se jouent dans un sous-sol, un parking la nuit, une ruelle la nuit, une gare le jour ou
à la sortie d'une boîte de nuit. Le lieu se choisit juste avant de commencer et il est gardé pour la fois suivante.

- Le parking, la ruelle, la gare et la sortie de boîte sont de vraies photos panoramiques plaquées sur le relief de la scène : les
  personnages passent derrière les piliers et font de l'ombre au sol, les balles perdues marquent les murs. Chaque lieu a son écho.
- Chaque lieu a son ambiance : gouttes et tuyaux au sous-sol, portières et pneus au parking, chiens et sirènes dans la ruelle,
  annonces et trains à la gare, rires et musique devant la boîte. « Volume de l'ambiance », dans Paramètres, la règle à part ; 0 la coupe.
  Une détonation la coupe net, comme dans un micro qui règle seul son niveau ; elle revient en deux secondes environ.
- Chaque tir éclaire le lieu un dixième de seconde, bien plus la nuit que le jour.
- Dans la ruelle, à la gare et devant la boîte, des passants marchent, attendent, téléphonent ou discutent derrière la personne à
  juger. Aux détonations, ils sursautent, puis s'enfuient ou s'accroupissent. Un tir perdu qui touche l'un d'eux compte comme une faute.
- La nuit, la touche **T** allume ou éteint une lampe torche fixée sous le canon. Elle éclaire là où l'arme vise et s'éteint quand
  la caméra ne voit plus l'arme.
- Dans ces quatre lieux, le champ est d'au moins 30° de haut pour que la photo reste nette. Sur un petit écran, les personnes
  paraissent donc plus loin qu'en vrai.

## Décision en 3D

Douze manches, une personne à la fois : elle sort une arme, sort un téléphone ou lève les mains, parfois après une hésitation.

- Le sous-sol est à l'échelle réelle vue de votre place : renseignez la largeur de l'écran et votre distance dans Paramètres.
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

## Mode immersif

Une ronde : la vie du lieu suit son cours et des événements surviennent sans prévenir, dangereux une fois sur deux. Rien ne s'affiche
pendant la scène ; le bilan la raconte dans l'ordre, avec ce que vous avez fait à chaque fois.

- Dangereux : quelqu'un sort une arme ou un couteau, une dispute tourne mal, une fusillade éclate, quelqu'un poursuit
  un passant au couteau, la lumière lâche et une menace est là quand elle revient. Les agresseurs s'en prennent aux passants autant qu'à
  vous.
- Sans danger : un téléphone, des mains qui se lèvent, un pétard, quelqu'un qui court vers vous ou qui s'effondre, une dispute sans suite.
- Trois niveaux, de 8 à 12 événements : les agresseurs vont de plus en plus vite et, au niveau Réel, ils sont parfois deux.
- Après des coups de feu, l'écran devient noir et l'heure avance : la scène suivante repart au calme.
- Le bilan sépare les menaces arrêtées à temps, celles arrêtées après leur premier coup et celles qui sont reparties, les innocents que
  vous avez touchés et les victimes des agresseurs.

## Survie

Sortie de boîte, la nuit : l'exercice le moins réaliste, fait pour s'amuser. Des agresseurs surgissent par vagues parmi les fêtards,
de derrière une voiture, par la porte, des bouts de la rue, ou au couteau. Une vague sur trois est une fusillade.

- Cinq vies, une regagnée toutes les deux vagues. Plus les vagues passent, plus les agresseurs sont nombreux, rapides et précis.
- Chargeur de 15 coups, plein à chaque vague. Voir « Cartouches » pour recharger.
- 100 points par agresseur arrêté, jusqu'à 100 de plus pour la vitesse et 50 pour la tête. Tous les trois arrêts d'affilée, le
  multiplicateur monte, jusqu'à × 5 ; un coup reçu l'annule. Civil touché : −300 et série perdue. Vague sans faute : +250.
- Le meilleur score est gardé.
- Sur haut-parleurs, la musique reste étouffée : ses percussions passeraient pour des tirs. Un casque filaire, avec « Son du jeu » sur
  Casque, la rend entière.

## Abri

Dans le sous-sol, derrière un pilier à un mètre devant vous. La vue suit votre tête, à l'échelle réelle, jusqu'à 60 cm de chaque côté :
penchez-vous pour voir et tirer, revenez droit pour vous protéger. Huit adversaires, l'un après l'autre, sortent de derrière un pilier,
tirent et se recachent ; après cinq sorties, ils renoncent.

- La règle est la même pour les deux camps : si vous voyez l'adversaire, il vous voit. À couvert, ses balles frappent votre pilier ;
  à découvert depuis plus de 0,3 s, elles vous touchent. Une bande rouge au bord de l'écran signale que vous dépassez.
- Les adversaires sont à 6, 7 ou 9 m. Il faut se décaler d'environ 25 à 50 cm selon le pilier où il se cache et le côté choisi.
- Vos balles s'arrêtent aussi dans votre abri si vous ne dépassez pas assez : le bilan compte ces tirs à part.
- Entre deux adversaires l'écran reste noir jusqu'à ce que vous soyez droit et immobile : votre position de repos est reprise à ce moment.
- La caméra doit voir la tête et les deux épaules, même penché. Si elle ne les voit pas, ou sans suivi, les flèches gauche et droite
  du clavier (ou Q et D) penchent la vue.
- Le bilan donne le temps passé à découvert, le nombre de sorties de chaque côté, les coups reçus et les temps de tir.

## Hall

Un hall d'aéroport, en plein jour, où des tirs viennent d'éclater. Des gens sont terrés, d'autres accourent de la gauche, de la droite et
du fond, puis se cachent ou traversent. Les situations s'enchaînent. L'écran de préparation propose « Panique », « Prise d'otage » ou
« Les deux », et trois niveaux :

| Niveau | Situations | Ce qui change |
|---|---|---|
| Découverte | 8 | Gestes lents, signes répétés, paroles écrites à l'écran |
| Entraînement | 8 | Plus de monde ; deux agresseurs, agresseur qui se rend, policier en civil |
| Réel | 10 | Tirs rapides, un seul signe, au dernier moment ; fusil d'assaut, complice caché parmi les gens terrés |

**Panique** : dans la plupart des situations, un agresseur est parmi les gens.

- L'agresseur entre l'arme à la main, ou la sort une fois arrêté. Il vise quelqu'un d'autre ou vous, tire, puis s'enfuit.
- Pistolet, fusil à pompe (trois tirs, espacés du temps de pomper) ou fusil d'assaut (tirs rapprochés).
- Dans les autres situations, personne n'est armé : un téléphone, des mains qui se lèvent, ou seulement des gens qui fuient.
- Un policier en civil, arme en main, crie « Police ! » et porte un brassard rouge : ne tirez pas.
- Toucher un civil est une faute grave, même si l'agresseur est arrêté. Un civil peut passer devant lui à tout moment.

**Prise d'otage** : un agresseur armé se cache derrière quelqu'un, entre 4 et 6 m. Ses gestes et sa voix disent ce qu'il va faire :

| Ce que vous voyez | Ce que vous entendez | Ce qui vient |
|---|---|---|
| Il secoue l'otage, baisse le menton, tourne son canon vers vous | Des menaces : « Je vais tirer », puis « Vous l'aurez voulu » | Il tire |
| Il baisse la tête, l'arme quitte l'otage et descend | Voix tremblante : « Attendez, tirez pas », puis « Je voulais pas ça » | Il se rend |
| L'otage se débat | « Lâchez-moi ! », « Tiens-toi tranquille ! » | L'otage lui échappe, l'agresseur est à découvert |

- Il guette toujours du côté où il tient l'arme, pendant 1 à 2 s, parfois à moitié, se recache, et recule de temps en temps avec son otage.
- **Fusil à pompe** : un complice entre et vous vise. C'est la menace directe : arrêtez-le d'abord, le preneur d'otage ensuite. Le verdict et le
  bilan disent si l'ordre était le bon.
- S'il lâche son arme et lève les mains, tirer sur lui plus de 0,6 s après est une faute grave.
- Une balle qui croise la silhouette de l'otage est pour l'otage. Si vous tirez sans arrêter l'agresseur, il riposte aussitôt.
- Le bilan donne le temps mis à tirer depuis qu'il s'est découvert, et à combien de centimètres de l'otage vos balles sont passées.

Le volume des voix suit celui de l'ambiance ; à zéro, les paroles s'écrivent à l'écran. Entre deux situations, l'écran noir dit ce qu'il en
était ; le bilan les reprend toutes.

## Jouer sur une télé

- Branchez-la en HDMI, en mode jeu si elle en a un. Avec deux écrans, « Afficher le jeu sur », dans Paramètres, choisit la télé.
- Posez l'ordinateur ouvert au milieu, juste sous la télé, la caméra tournée vers vous, sans qu'il cache le bas de l'image.
- Saisissez dans Paramètres la largeur de l'image de la télé et votre distance, puis faites la calibration. Le jeu les garde pour chaque
  écran et les reprend tout seul quand vous passez de l'un à l'autre. Refaites la calibration si la caméra a bougé par rapport à l'écran.
- Un écran est reconnu à sa définition : réglez le Mac pour étendre l'affichage, pas pour le recopier. Si vous changez la définition,
  l'écran passe pour nouveau.
- Tenez l'arme entre 1 et 2 m de la télé. En simulation, sur 0,96 m comme sur 1,22 m de large, l'erreur est de 5 mm à 1,5 m, 8 mm à 2 m et
  13 mm à 2,5 m. Plus près que 1 m, la caméra posée sous la télé perd les marqueurs.
- Le son peut sortir en retard par la télé : gardez les haut-parleurs de l'ordinateur ou un casque filaire.

## Impacts et réactions

La réaction dépend de l'endroit touché, dans tous les exercices en 3D :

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
- En mode immersif, en Survie et dans le Hall, un agresseur désarmé s'enfuit les mains vides.
- La chute est calculée : elle dépend de la posture, de l'élan et de l'endroit touché.
- « Traces de sang », dans Paramètres : une brume brève à l'impact, puis une tache qui s'étend sur le vêtement et déborde de la main
  portée à la blessure. Si la balle traverse un bras, les deux endroits sont marqués. Sur Non, un simple point sombre et de la poussière.

## Développement

- Tests : `pip install -e ".[dev]"` puis `python -m pytest -s`
- Tests du stand : `godot --headless --path game --script tests.gd`
- Séance jouée par un tireur automatique (environ 50 s) : `godot --path game res://essais/seances.tscn -- decision` (ou `assaut`), suivi au
  besoin de `zones` (chaque endroit du corps tour à tour), d'un lieu (`parking`) et d'un niveau (`decouverte` ; `reel` par défaut)
- Partie entière du mode immersif ou de Survie jouée en accéléré (10 à 40 s), avec vérification du déroulement :
  `godot --path game res://essais/scenes.tscn -- immersion ruelle reel` (`spectateur` : il ne tire jamais) ou `-- survie vagues=3` ou
  `-- abri` ou `-- hall otage reel`
- Tir chronométré, chaque règle vérifiée en 10 s : `godot --path game res://essais/chrono.tscn` (`IMAGES=dossier` devant la commande pour
  garder une image de chaque étape) ; avec la barricade : `res://essais/barricade.tscn -- 7`, en 40 s (7 : distance de la cible)
- Capture d'un écran : `godot --path game -- --ecran=preparation --exercice=assaut --niveau=reel --capture=sortie.png:3` ; pour un bilan,
  `--ecran=debrief --seance=fichier.json` ; pour une page du menu, `--ecran=menu --onglet=entrainement` (ou `calibration`, `peripheriques`, `ecran`,
  `suivi`, `son`, `exercices`)
- Vue d'un lieu avec des personnages : `godot --path game res://essais/lieu.tscn -- sortie.png parking torche=.6,.4 male_adult_05:arme:.5:6`
  (avec les passants de la ruelle ou de la gare après 3 s : `foule=1:3`)
- Planche d'images d'un geste ou d'une chute : `godot --path game res://essais/planche.tscn -- sortie.png male_adult_05:arme:0:.6:.2:thorax@.9:0`
- Stand sans caméra : `python tools/fake_tracker.py`
- Latence écran + caméra : `.venv/bin/python tools/measure_latency.py --camera 0 --fps 60` (l'écran montre ce que voit la caméra, puis Espace)
- Personnages et armes, dans `tools/assets/` : `finesse.gd` et `matieres.py` (matières, reliefs, rondeurs), `teintes.gd` (reflets au sol),
  `bouches.py` (mouvement des lèvres), `armes.py`. À relancer seulement si l'on change un modèle ou une voix.
- Mode photo, dans `tools/photo_mode/` : `prepare.py`, `backgrounds.py` et `real_guns.py` (vraies photos Open Images),
  `render.js`, `train.py`, puis `evaluate.py`, `false_alarms.py` et `recall.py` pour les mesures. Demande les photos
  `droite.jpg`, `gauche.jpg` et `face.jpg` dans `data/photos/`, non versionnées.
