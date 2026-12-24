extends Control
## Un tireur automatique passe le tir chronométré derrière la barricade, tête suivie par une caméra simulée, l'horloge étant imposée. Pas en --headless.
## Il s'approche de l'écran pour lancer l'exercice, puis pendant chaque résultat, et revient à sa place.
## godot --path game res://essais/barricade.tscn -- [distance] [pente de la caméra] [tard : il traîne près de l'écran]      (IMAGES=dossier : une image de chaque étape ; SEANCE=fichier.json : pour voir le bilan)

const STEP := 1.0 / 60
const LOW := .42           # m, de combien ce tireur descend quand il s'accroupit
const FOCAL := .63         # de la caméra, en largeurs d'image
const PLACE := 1.4         # m, de la caméra au tireur
const NEAR := .7           # m, quand il touche au clavier
const ABOVE := .35         # m, de sa tête à la caméra
const SHAKE := .003        # m, erreur de chaque mesure
const TURNED := .75        # ses épaules paraissent moins larges quand il vise
## Ce qu'il fait à chaque passage ; la première fois, ce qu'il faut. bas : n'est pas relevé avant le bip ; bouge : part avant le bip ;
## bois : tire trop tôt ; autre : reste debout et passe par une autre ouverture.
const DOES := ["", "", "", "", "", "bas", "bouge", "bois", "autre", "perdue"]
var game: Chrono
var fails := 0
var images := OS.get_environment("IMAGES")
var _t := 1000.0
var _over := false
var _was := ""
var _at := 0.0
var _to := Vector2.ZERO    # où il va : m vers la droite, m vers le bas
var _head := Vector2.ZERO
var _far := NEAR
var _tilt := .12           # pente de la caméra, vers le haut
var _late := false
var _leaves := 1002.0      # quand il quitte l'écran
var _wide := 1.0
var _luck := RandomNumberGenerator.new()
var _waits := {}           # passage -> s passées à attendre qu'il soit droit, l'arme à l'étui
var _next := 0
var _moved := false        # rien à faire avant le bip
var _done := false         # il a déjà bougé trop tôt
var _waited := false       # le jeu a attendu qu'il se relève
var _kept := []

func check(ok: bool, what: String) -> void:
	print(("ok      " if ok else "ECHEC   ") + what)
	fails += int(not ok)

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	Session.keep_files = false
	Session.volume = 0.0
	Session.ambience = 0.0
	Session.reload = false
	Session.obstacle = true
	Session.passes = DOES.size()
	Session.order = "cinq_torses"
	var said := OS.get_cmdline_user_args()
	Session.range_m = int(said[0]) if said else 7
	_tilt = float(said[1]) if said.size() > 1 else _tilt
	_late = "tard" in said
	_leaves = 1005.0 if _late else 1002.0
	_luck.seed = 1
	Session.bests = {}
	Tracker.simulated = _t
	Tracker.set_process(false)
	Tracker.connected = true
	Tracker.valid = false
	game = Chrono.new()
	game.set_anchors_preset(PRESET_FULL_RECT)
	game.connect("goto", func(_screen, _args): _over = true)
	add_child(game)
	game.set_process(false)
	RenderingServer.render_loop_enabled = false
	Engine.max_fps = 0
	var n := 0
	while not _over and _t < 1000.0 + 600.0:
		_t += STEP
		Tracker.simulated = _t
		_head = _head.move_toward(_to, 1.6 * STEP)
		_far = move_toward(_far, NEAR if _t < _leaves else PLACE, .9 * STEP)
		if game.phase == "cible":
			_leaves = _t + (5.0 if _late else 0.0)
		if game.phase == "étui":
			_waits[game.rounds.size()] = _waits.get(game.rounds.size(), 0.0) + STEP
		n += 1
		if n % 2 == 0 and not (_does() == "perdue" and game.phase == "feu" and _t > _at + 1.0):
			var k := FOCAL / _far
			_wide = lerpf(_wide, TURNED if game.phase in ["bas", "feu"] else 1.0, .1)
			var off := func() -> float: return _luck.randfn(0, SHAKE) * k
			Tracker._handle({"type": "head", "seen": true, "x": .03 + _head.x * k + off.call(), "y": (ABOVE - _head.y) * k - _tilt * FOCAL + off.call(),
				"width": Penche.SHOULDERS * k * _wide * _luck.randfn(1, .02), "face": .15 * k * _luck.randfn(1, .04), "age": .03}, _t)
		game._process(STEP)
		_play()
		if images:
			await _pictures()
		await get_tree().process_frame
	Tracker.connected = false
	_verify()
	if OS.has_environment("SEANCE"):
		FileAccess.open(OS.get_environment("SEANCE"), FileAccess.WRITE).store_string(JSON.stringify(Session.last))
	get_tree().quit(int(fails > 0))

func _does() -> String:
	return DOES[mini(game.rounds.size(), DOES.size() - 1)]

func _pictures() -> void:
	var since := _t - _at
	var port: String = game.order.get("port", "")
	if game.phase in ["droit", "bas", "relevé", "consigne", "attention"] and since > (1.6 if game.phase == "consigne" else .4 if game.phase != "bas" else .1):
		await _picture(game.phase)
	elif game.phase == "feu" and since < .2:
		await _picture("bip")
	elif game.phase == "feu" and since > .15 and _next == 0 and _head != _to and _to != Vector2.ZERO:
		await _picture("va_" + port)
	elif game.phase == "feu" and _next == 1:
		await _picture("tir_" + port + _does())
	elif game.phase == "cible" and since > 1.5:
		await _picture("cible_" + port)

func _picture(name: String) -> void:
	if not _kept.has(name):
		_kept.append(name)
		await get_tree().process_frame
		RenderingServer.force_draw()
		get_viewport().get_texture().get_image().save_png("%s/%02d_%s.png" % [images, _kept.size(), name])

## Où mettre sa vraie tête pour que celle du jeu soit là.
func _real(p: Vector2) -> Vector2:
	var free := Barricade.FREE
	return Vector2(p.x, p.y if p.y <= free else free + (p.y - free) * (LOW - free) / (Barricade.DOWN - free))

func _pull() -> void:
	var at := game.target.world(Vector2(360, 540))
	Tracker.aim = game.seen_at(at)
	Tracker.valid = true
	Tracker._pull()
	Tracker.shot.emit({"valid": true, "time": _t - .03, "trace": [], "pos": Tracker.aim})

func _play() -> void:
	if game.phase != _was:
		_was = game.phase
		_at = _t
		_next = 0
		if game.phase == "attention":
			_moved = _done or _does() != "bouge"
			_done = _done or not _moved
		Tracker.valid = game.phase == "bas"
	var since := _t - _at
	match game.phase:
		"droit", "relevé", "prêt", "consigne", "faux départ":
			_to = Vector2.ZERO if _does() != "bas" or _waited else Vector2(0, LOW)
		"bas":
			_to = Vector2(.02, LOW)
		"étui":
			if since > 4.0:
				_waited = true
			_to = Vector2.ZERO if _does() != "bas" or _waited else Vector2(0, LOW)
		"attention":
			if not _moved and since > .4:
				_to = Vector2(.1, LOW)
				_moved = since > .8
		"feu":
			var there := Barricade.stand_at("marche_haute" if _does() == "autre" else game.order.port, game.target.dist, 1.43)
			var early := _does() == "bois" and _next == 0
			_to = Vector2.ZERO if early else _real(there)
			if _next < 5 and (since > .1 if early else _head == _to and since > 1.2 + _next * .3):
				_pull()
				_next += 1
		_:
			Tracker.valid = false
			_to = Vector2.ZERO

func _verify() -> void:
	var passes: Array = Session.last.get("passes", [])
	check(_over and passes.size() == DOES.size(), "%d passages terminés en %.0f s" % [passes.size(), _t - 1000.0])
	check(absf(game._low - LOW) < .06, "position basse mesurée : %.2f m" % game._low)
	var longest: float = range(DOES.size()).filter(func(i): return DOES[i] != "bas").map(func(i): return _waits.get(i, 0.0)).max()
	check(longest < (5.0 if _late else 2.0), "revenu à sa place, il est reconnu debout : %.1f s d'attente au plus" % longest)
	check(_waited, "le jeu attend qu'il se relève")
	var ports := {}
	for i in passes.size():
		var p: Dictionary = passes[i]
		var does: String = DOES[i]
		if i < 5:
			ports[p.port] = true
		print("        %d %s %s : %s, %d points, %s, 1er tir %s" % [i + 1, p.port, does, p.shots.map(func(s): return s.via), p.points, p.faults, p.first_s])
		if does == "bois":
			check(p.shots.size() == 5 and p.shots[0].via == "bois" and p.points == 10 and p.faults == ["4 torse sur 5"], "tir dans le panneau : impact manquant")
		elif does == "autre" and p.port != "marche_haute":
			check(p.shots.all(func(s): return s.via == "marche_haute") and p.points == 15 and p.faults == ["autre ouverture"], "autre ouverture : dix points de moins")
		else:
			check(p.shots.size() == 5 and p.shots.all(func(s): return s.via == p.port) and p.points == 25, "par la bonne ouverture : tout compte")
		check(p.false_starts == int(does == "bouge"), "%d faux départ" % p.false_starts)
	check(ports.size() == 5, "les cinq ouvertures, avant d'en reprendre une")
