extends Control
## Un tireur automatique passe au tir chronométré et en vérifie chaque règle, l'horloge étant imposée. Pas en --headless.
## godot --path game res://essais/chrono.tscn      (IMAGES=dossier : une image de chaque étape ; SEANCE=fichier.json : pour voir le bilan)

const STEP := 1.0 / 60
const SPOTS := {"tête A": Vector2(360, 96), "tête C": Vector2(330, 200), "torse A": Vector2(372, 520), "torse C": Vector2(180, 600),
	"torse D": Vector2(60, 620), "à côté": Vector2(790, 420)}
## shots : instant après le bip, endroit ; « bruit » : son entendu l'arme à l'étui ; « non vu » : tir, l'arme perdue par la caméra.
## away : l'arme sort de l'écran à cet instant, pour cette durée ; swap : la caméra voit alors changer de chargeur, à cet instant. early : ce qui se passe avant le bip. left, then : cartouches avant, après.
const PLANS := [
	{"name": "sans faute", "order": "tetes_torses", "shots": [[1.40, "tête A"], [1.75, "tête C"], [2.20, "torse A"], [2.45, "torse C"]], "points": 16},
	{"name": "tir de trop", "order": "cinq_torses", "shots": [[1.5, "torse A"], [1.7, "torse A"], [1.9, "torse C"], [2.1, "torse D"], [2.3, "torse A"], [2.5, "torse A"]],
		"points": 13, "faults": ["1 tir de trop"]},
	{"name": "tête manquée", "order": "tetes_torses", "shots": [[1.4, "tête A"], [1.8, "à côté"], [2.2, "torse A"], [2.4, "torse A"]], "points": 5, "faults": ["1 tête sur 2"]},
	{"name": "bruit de l'étui", "order": "deux_tirs", "left": 10, "shots": [[.5, "bruit"], [1.6, "torse A"], [1.8, "tête A"]], "points": 10, "then": 8},
	{"name": "arme sortie trop tôt", "order": "torses_tete", "early": "arme", "shots": [[1.3, "torse A"], [1.5, "torse A"], [2.0, "tête A"]], "points": 15},
	{"name": "tir avant le bip", "order": "deux_tirs", "early": "tir", "shots": [[1.3, "torse A"], [1.5, "torse C"]], "points": 8},
	{"name": "bruit avant le bip", "order": "deux_tirs", "early": "bruit", "shots": [[1.3, "torse A"], [1.5, "torse A"]], "points": 10},
	{"name": "rechargement", "order": "rechargement", "shots": [[1.4, "torse A"], [1.7, "torse A"], [2.6, "bruit"], [4.2, "torse A"], [4.4, "torse A"]],
		"away": [1.9, 2.0], "points": 20, "reload": 2.5},
	{"name": "chargeur changé devant la caméra", "order": "rechargement", "left": 9, "shots": [[1.4, "torse A"], [1.7, "torse A"], [3.1, "torse A"], [3.3, "torse A"]],
		"away": [1.9, 1.0], "swap": 2.8, "points": 20, "reload": 1.4, "then": 13},
	{"name": "arme penchée sans changer de chargeur", "order": "rechargement", "shots": [[1.4, "torse A"], [1.7, "torse A"], [4.4, "torse A"], [4.6, "torse A"]],
		"away": [1.9, 2.3], "swap": 99.0, "points": 10, "faults": ["rechargement oublié"], "then": 11},
	{"name": "chargeur vide, changé devant la caméra", "order": "cinq_torses", "left": 3, "shots": [[1.4, "torse A"], [1.7, "torse A"], [2.0, "torse A"], [3.4, "torse A"], [3.6, "torse A"]],
		"away": [2.2, 1.0], "swap": 3.1, "points": 25, "reload": 1.4, "then": 13},
	{"name": "arme baissée entre deux tirs", "order": "torses_tete", "left": 10, "shots": [[1.4, "torse A"], [1.7, "torse A"], [4.6, "tête A"]], "away": [1.9, 2.4],
		"points": 15, "then": 7},
	{"name": "rechargement oublié", "order": "rechargement", "shots": [[1.4, "torse A"], [1.7, "torse A"], [2.0, "torse A"], [2.3, "torse A"]], "points": 10,
		"faults": ["rechargement oublié"]},
	{"name": "tir non vu", "order": "deux_tirs", "shots": [[1.4, "torse A"], [1.7, "non vu"]], "points": 5},
	{"name": "chargeur vide", "order": "cinq_torses", "left": 3, "shots": [[1.4, "torse A"], [1.7, "torse A"], [2.0, "torse A"], [2.3, "torse A"], [4.6, "torse A"], [4.9, "torse A"]],
		"away": [2.5, 1.9], "points": 25, "reload": 2.6, "blank": 3},
	{"name": "aucun tir", "order": "cinq_torses", "shots": [], "points": 0, "faults": ["0 torse sur 5"]},
]
var game: Chrono
var fails := 0
var images := OS.get_environment("IMAGES")
var _t := 1000.0
var _over := false
var _next := 0             # prochain tir du plan
var _swapped := false      # chargeur déjà changé
var _early := 0            # avant le bip : pas encore, en cours, fait
var _at := 0.0
var _beeps := []           # attente entre « Attention » et chaque bip
var _was := ""
var _left := []            # cartouches après chaque passage
var _kept := []

func check(ok: bool, what: String) -> void:
	print(("ok      " if ok else "ECHEC   ") + what)
	fails += int(not ok)

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	Session.keep_files = false
	Session.volume = 0.0
	Session.ambience = 0.0
	Session.reload = true
	Session.passes = PLANS.size()
	Session.order = PLANS[0].order
	Session.bests = {}
	var chosen := Session.voice
	for who in Sons.SPEAKERS:
		Session.voice = who
		var lasts := Sons.LINES.map(func(l): return Sons.say(l))
		check(lasts.max() == 0.0 if who == "" else lasts.min() > .2 and lasts.max() < 4.0, "instructeur « %s » : %.1f à %.1f s" % [Sons.SPEAKERS[who],
			lasts.min(), lasts.max()])
	Session.voice = chosen
	Tracker.simulated = _t
	Tracker.set_process(false)
	Tracker.connected = true
	Tracker.valid = false
	game = Chrono.new()
	game.set_anchors_preset(PRESET_FULL_RECT)
	game.connect("goto", func(_screen, _args): _over = true)
	add_child(game)
	game.set_process(false)
	game.magazine.set_process(false)
	RenderingServer.render_loop_enabled = false
	Engine.max_fps = 0
	while not _over and _t < 1000.0 + 900.0:
		_t += STEP
		Tracker.simulated = _t
		game._process(STEP)
		game.magazine._process(STEP)
		_play()
		if images:
			await _picture_steps()
		await get_tree().process_frame
	Tracker.connected = false
	_verify()
	if OS.has_environment("SEANCE"):
		FileAccess.open(OS.get_environment("SEANCE"), FileAccess.WRITE).store_string(JSON.stringify(Session.last))
	get_tree().quit(int(fails > 0))

## Garde une image de cette étape, si on l'a demandé.
func _picture(name: String) -> void:
	if images and not _kept.has(name):
		_kept.append(name)
		await get_tree().process_frame
		RenderingServer.force_draw()
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [images, name])

func _picture_steps() -> void:
	var since := _t - _at
	var n := game.rounds.size()
	if n == 0 and game.phase in ["consigne", "chargez", "étui", "prêt", "attention"] and since > (1.8 if game.phase == "consigne" else .6):
		await _picture("%d_%s" % [["consigne", "chargez", "étui", "prêt", "attention"].find(game.phase), game.phase])
	elif game.phase == "feu" and n in [0, 7] and _next > 1:
		await _picture("5_feu_%d" % n)
	elif game.phase == "faux départ" and since > .5:
		await _picture("6_faux_depart")
	elif game.phase == "cible" and since > 1.5:
		await _picture("7_cible_%02d" % n)

func _pull(where: String) -> void:
	Tracker._pull()
	if Tracker._blank:
		return
	var seen: bool = where in SPOTS
	if seen:
		Tracker.aim = game.seen_at(game.target.world(SPOTS[where]))
	Tracker.shot.emit({"valid": seen, "time": _t, "trace": [], "pos": Tracker.aim if seen else Vector2(-9, -9)})

func _play() -> void:
	if game.phase != _was:
		if game.phase == "consigne" and _was in ["", "retour"]:
			_next = 0
			_early = 0
			_swapped = false
			if game.rounds.size() < PLANS.size() - 1:      # la consigne du passage d'après
				Session.order = PLANS[game.rounds.size() + 1].order
			var left: int = PLANS[game.rounds.size()].get("left", 0)
			if left:
				game.magazine.fill(left)
		if game.phase == "feu":
			_beeps.append(game.run.go - _at)
		elif game.phase == "cible":
			_left.append(game.magazine.left)
		_was = game.phase
		_at = _t
	if game.rounds.size() >= PLANS.size():
		return
	var plan: Dictionary = PLANS[game.rounds.size()]
	match game.phase:
		"attention":
			if plan.has("early") and _early == 0 and _t > _at + .5:
				_early = 1
				if plan.early == "bruit":
					_pull("bruit")
				else:
					Tracker.aim = Vector2(.5, .9)
					Tracker.valid = true
					if plan.early == "tir":
						_pull("torse A")
		"faux départ":
			Tracker.valid = false
		"feu":
			var since: float = _t - game.run.go
			var out: Array = plan.get("away", [99.0, 0.0])
			var first: float = plan.shots.filter(func(s): return s[1] != "bruit").map(func(s): return s[0]).min() if plan.shots else 99.0
			Tracker.valid = since > first - .3 and (since < out[0] or since > out[0] + out[1])
			Tracker.leaning = plan.has("swap") and since > out[0] and since < out[0] + out[1]
			if not _swapped and since >= plan.get("swap", INF):
				_swapped = true
				Tracker._handle({"type": "reload", "age": .04}, _t)
			if _next < plan.shots.size() and since >= plan.shots[_next][0]:
				_pull(plan.shots[_next][1])
				_next += 1
		_:
			Tracker.valid = false

func _verify() -> void:
	var passes: Array = Session.last.get("passes", [])
	check(_over and passes.size() == PLANS.size(), "%d passages terminés en %.0f s" % [passes.size(), _t - 1000.0])
	for i in passes.size():
		var plan: Dictionary = PLANS[i]
		var p: Dictionary = passes[i]
		var real: Array = range(plan.shots.size()).filter(func(k): return plan.shots[k][1] != "bruit" and k != plan.get("blank", -1)).map(func(k): return plan.shots[k])
		print("        %s : %s, %d points sur %d, %s, 1er tir %s, dernier %s, facteur %.2f, rechargement %s" % [plan.name, p.shots.map(func(s): return Cible.told(s)), p.points, p.most,
			p.faults, p.first_s, p.total_s, p.factor, p.reload_s])
		check(p.points == plan.points and p.faults == plan.get("faults", []), "%s : note" % plan.name)
		var ok: bool = p.shots.size() == real.size()
		for k in real.size() if ok else 0:
			var said := Cible.told(p.shots[k]).replace(",", "").replace("manqué", "à côté")
			ok = ok and said == real[k][1] and absf(p.shots[k].t - real[k][0]) < STEP * 1.5
		check(ok, "%s : chaque tir, son instant et sa zone" % plan.name)
		check(p.false_starts == int(plan.get("early", "bruit") != "bruit"), "%s : %d faux départ" % [plan.name, p.false_starts])
		if plan.has("then"):
			check(_left[i] == plan.then, "%s : %d cartouches ensuite" % [plan.name, _left[i]])
		if plan.has("reload"):
			check(p.reload_s != null and absf(p.reload_s - plan.reload) < STEP * 2, "%s : %s s entre les deux tirs" % [plan.name, p.reload_s])
	check(_beeps.min() >= Chrono.WAIT.x and _beeps.max() <= Chrono.WAIT.y + 2.0, "bip %.1f à %.1f s après « Attention »" % [_beeps.min(), _beeps.max()])
	check(Session.bests.has("tetes_torses 7") and not Session.bests.has("rechargement 25"), "records gardés : %s" % [Session.bests])
	var tight := [Vector2(350, 380), Vector2(352, 388), Vector2(341, 393), Vector2(346, 371), Vector2(355, 399), Vector2(350, 381), Vector2(348, 385)]
	var tags := Chrono.beside(tight)
	var clear := true
	for i in tags.size():
		clear = clear and tight.all(func(h): return tags[i].distance_to(h) > 24.0) and tags.slice(0, i).all(func(o): return tags[i].distance_to(o) > 30.0)
	check(clear, "sept impacts dans le même trou : numéros lisibles")
