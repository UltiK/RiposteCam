extends Node
## Réglages du poste et sauvegarde des séances.

signal screen_changed

const PATH := "user://reglages.json"
var screen_w_cm := 60.0     # de l'écran où est le jeu
var distance_cm := 150.0
var screen := ""            # cet écran, nommé par sa taille en pixels
var screens := {}           # mesures données pour chaque écran : [largeur, distance] en cm
var monitor := 0            # écran où s'affiche le jeu, à partir de 1 ; 0 : celui que choisit l'ordinateur
var mode := "auto"
var volume := 60.0          # % du niveau maximal, pour les détonations
var ambience := 45.0        # % du niveau maximal, pour l'ambiance, les événements et la musique ; 0 : rien
var headphones := false     # au casque, le micro n'entend pas le jeu
var output := ""            # sortie son choisie ; vide : celle du système
var sensitivity := "normale"        # du micro : basse, normale ou haute
var laser := false          # point laser à l'endroit visé (touche L)
var laser_used := false     # allumé à un moment de l'exercice en cours
var torch := false          # lampe torche dans les lieux sombres (touche T)
var blood := true           # traces de sang sur les vêtements touchés
var reload := false         # cartouches comptées : il faut recharger (Survie les compte toujours)
var place := "sous_sol"     # lieu des exercices en 3D
var level := "decouverte"   # niveau de l'attaque au couteau et du mode immersif
var record := 0             # meilleur score en Survie
var voice := "homme_b"      # instructeur du stand de tir : une clé de Sons.SPEAKERS
var hall := "foule"        # situations du Hall : une clé de Hall.MODES
var order := "hasard"       # tir chronométré : consigne (voir Chrono.ORDERS) ou « hasard »
var range_m := 7            # distance de la cible
var passes := 5             # nombre de passages
var obstacle := false       # tir chronométré derrière la barricade
var bests := {}             # meilleur facteur pour chaque consigne et chaque distance
var last := {}
var _moving := false        # le jeu passe d'un écran à l'autre
var first_screen := ""      # écran des mesures et des calibrations d'avant les noms d'écran
var keep_files := true      # faux pendant les essais : ni réglages ni séances écrits

func _ready() -> void:
	if FileAccess.file_exists(PATH):
		var d = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if d is Dictionary:
			screen_w_cm = d.get("screen_w_cm", screen_w_cm)
			distance_cm = d.get("distance_cm", distance_cm)
			screens = d.get("screens", {})
			first_screen = d.get("first_screen", first_screen)
			if d.has("screen_w_cm") and not d.has("screens"):
				var wide := range(DisplayServer.get_screen_count()).map(func(i): return DisplayServer.screen_get_size(i).x / DisplayServer.screen_get_dpi(i) * 2.54)
				first_screen = name_of(nearest(wide, screen_w_cm))
				screens[first_screen] = [screen_w_cm, distance_cm]
			monitor = int(d.get("monitor", monitor))
			mode = d.get("mode", mode)
			volume = d.get("volume", volume)
			ambience = d.get("ambience", ambience)
			laser = d.get("laser", laser)
			headphones = d.get("headphones", headphones)
			sensitivity = d.get("sensitivity", sensitivity)
			output = d.get("output", output)
			torch = d.get("torch", torch)
			blood = d.get("blood", blood)
			reload = d.get("reload", reload)
			record = int(d.get("record", record))
			if d.get("voice") is bool:      # anciens réglages : oui ou non
				voice = voice if d.voice else ""
			elif d.get("voice") in Sons.SPEAKERS:
				voice = d.voice
			order = d.get("order", order)
			range_m = int(d.get("range_m", range_m))
			passes = int(d.get("passes", passes))
			bests = d.get("bests", bests)
			obstacle = d.get("obstacle", obstacle)
			if d.get("place") in Decor.PLACES:
				place = d.place
			if d.get("hall") in Hall.MODES:
				hall = d.hall
			if d.get("level") in Assaut.LEVELS:
				level = d.level

	use_output()
	var again := Timer.new()
	again.timeout.connect(use_output)
	again.timeout.connect(use_screen)      # télé débranchée, fenêtre déplacée
	add_child(again)
	again.start(2.0)

## Reprend les mesures de l'écran où est le jeu. Sur un écran nouveau, celles du précédent restent jusqu'à ce qu'on en donne.
func use_screen() -> void:
	if not _moving:
		enter_screen(name_of(DisplayServer.window_get_current_screen()))

static func name_of(i: int) -> String:
	var s := DisplayServer.screen_get_size(i)
	return "%d × %d" % [s.x, s.y]

## Rang de la largeur la plus proche de celle-ci, en proportion.
static func nearest(wide: Array, w: float) -> int:
	var off := wide.map(func(v): return absf(log(maxf(v, .1) / w)))
	return off.find(off.min())

func enter_screen(name: String) -> void:
	if name == screen:
		return
	screen = name
	if name in screens:
		screen_w_cm = screens[name][0]
		distance_cm = screens[name][1]
	save_settings()
	screen_changed.emit()

## Mesures données par le tireur pour l'écran où est le jeu.
func measured(w: float, d: float) -> void:
	screen_w_cm = w
	distance_cm = d
	if screen:
		screens[screen] = [w, d]

## Joue sur la sortie choisie, dès qu'elle est branchée ; sinon sur celle du système.
func use_output() -> void:
	var name := "Default"
	for d in AudioServer.get_output_device_list():
		if output and plain(d) == output:
			name = d
	if AudioServer.output_device != name:
		AudioServer.output_device = name

## Sorties branchées, celle du système à part.
func outputs() -> Array:
	return Array(AudioServer.get_output_device_list()).filter(func(d): return d != "Default").map(plain)

## Nom sans les espaces insécables de macOS.
static func plain(name: String) -> String:
	return " ".join(name.replace("\u00a0", " ").split(" ", false))

## Codes de sortie que comprend « ripostecam jouer » : rouvrir le jeu avec cet autre rendu.
const RELAUNCH := {"simple": 43, "avance": 44}

func use_render(kind: String) -> void:
	save_settings()
	if not OS.has_environment("RIPOSTECAM"):      # jeu ouvert seul
		var a := PackedStringArray(["--path", ProjectSettings.globalize_path("res://")])
		OS.set_restart_on_exit(true, a + PackedStringArray(["--rendering-method", "forward_plus"] if kind == "avance" else []))
	get_tree().quit(RELAUNCH[kind] if OS.has_environment("RIPOSTECAM") else 0)

func save_settings() -> void:
	if keep_files:
		FileAccess.open(PATH, FileAccess.WRITE).store_string(JSON.stringify(
			{"screen_w_cm": screen_w_cm, "distance_cm": distance_cm, "screens": screens, "first_screen": first_screen, "monitor": monitor, "mode": mode, "volume": volume, "ambience": ambience, "laser": laser,
				"headphones": headphones, "torch": torch, "blood": blood, "reload": reload, "place": place, "level": level, "sensitivity": sensitivity,
				"output": output,
				"record": record, "voice": voice, "hall": hall, "order": order, "range_m": range_m, "passes": passes, "obstacle": obstacle, "bests": bests}))
	send_screen()

## Met le jeu sur l'écran choisi, s'il est branché. Un Mac n'y déplace bien qu'une fenêtre : le plein écran est quitté, puis repris.
func show_on_monitor() -> void:
	if _moving:
		return
	if monitor < 1 or monitor > DisplayServer.get_screen_count() or DisplayServer.window_get_current_screen() == monitor - 1:
		use_screen()
		return
	_moving = true
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		await get_tree().create_timer(1.2).timeout      # le temps de l'animation du Mac
	DisplayServer.window_set_size(DisplayServer.screen_get_size(monitor - 1) / 2)
	DisplayServer.window_set_current_screen(monitor - 1)
	await get_tree().create_timer(.3).timeout
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	await get_tree().create_timer(1.2).timeout
	_moving = false
	use_screen()
	send_screen()      # ses proportions peuvent être autres

func screen_h_cm() -> float:
	# Le jeu remplit l'écran : ses proportions sont celles de l'affichage.
	var s := DisplayServer.window_get_size()
	return screen_w_cm * s.y / maxf(s.x, 1.0)

func send_screen() -> void:
	Tracker.send({"cmd": "screen", "w": screen_w_cm / 100.0, "h": screen_h_cm() / 100.0, "name": screen, "first": first_screen})
	Tracker.send({"cmd": "mode", "value": mode})
	Tracker.send({"cmd": "sensitivity", "value": sensitivity})

## Pixels du canevas par cm réel sur l'écran, par axe.
func px_per_cm(view: Vector2) -> Vector2:
	return Vector2(view.x / screen_w_cm, view.y / screen_h_cm())

func store(result: Dictionary) -> void:
	result.laser = laser_used
	last = result
	if not keep_files:
		return
	DirAccess.make_dir_recursive_absolute("user://seances")
	var name := Time.get_datetime_string_from_system().replace(":", "-")
	var f := FileAccess.open("user://seances/%s-%s.json" % [name, result.mode], FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(result, " "))
