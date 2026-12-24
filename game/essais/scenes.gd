extends Control
## Un tireur automatique joue une partie entière d'un mode à scène continue et en vérifie le déroulement. L'horloge est imposée : la partie
## défile plus vite qu'en vrai. Pas en --headless : la silhouette n'y est pas chargée.
## godot --path game res://essais/scenes.tscn -- immersion [lieu] [niveau] [--graine=1] [spectateur]      (spectateur : il ne tire jamais)
## godot --path game res://essais/scenes.tscn -- survie [--graine=1] [vagues=4]      (il cesse de tirer après ce nombre de vagues)
## godot --path game res://essais/scenes.tscn -- abri [--graine=1]      (il se penche, tire et revient ; il reste caché, puis à découvert)
## godot --path game res://essais/scenes.tscn -- hall [foule|otage|melange] [niveau] [--graine=1] [spectateur]      (il touche un civil à la 1re situation sans
## agresseur, un otage, et un agresseur qui s'est rendu)
## godot --path game res://essais/scenes.tscn -- survie tireur=1.2,.7      (il met 1,2 s à réagir et touche 7 fois sur 10, jusqu'à perdre)

const STEP := 1.0 / 60
const REACTION := .55      # s entre l'arme visible et le premier tir
const AGAIN := .38
var game: SceneVivante
var mode := "immersion"
var fails := 0
var shoots := true
var _t := 1000.0
var _shot_at := -10.0
var _over := false
var _was := {}
var last_wave := 4
var skill := PackedFloat64Array()      # temps de réaction et adresse d'un tireur ordinaire, pour régler la difficulté
var _deaf := 0.0           # s pendant lesquelles les détonations adverses rendraient le micro sourd, sur haut-parleurs
var _tense := 0.0          # s où une menace agit
var _seen := {}            # ce que Survie a montré, pour la vérification

func check(ok: bool, what: String) -> void:
	print(("ok      " if ok else "ECHEC   ") + what)
	fails += int(not ok)

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	Session.level = "entrainement"
	Session.keep_files = false
	Session.volume = 0.0
	Session.ambience = 0.0
	for a in OS.get_cmdline_user_args():
		if a in ["immersion", "survie", "abri", "hall"]:
			mode = a
		elif a in Hall.MODES:
			Session.hall = a
		elif a in Decor.PLACES:
			Session.place = a
		elif a in Assaut.LEVELS:
			Session.level = a
		elif a.begins_with("--graine="):
			seed(int(a.get_slice("=", 1)))
		elif a.begins_with("vagues="):
			last_wave = int(a.get_slice("=", 1))
		elif a.begins_with("tireur="):
			skill = a.get_slice("=", 1).split_floats(",")
		elif a == "spectateur":
			shoots = false
	Tracker.simulated = _t
	Tracker.set_process(false)
	Tracker.valid = true
	game = load("res://scripts/%s.gd" % mode).new()
	game.set_anchors_preset(PRESET_FULL_RECT)
	game.connect("goto", func(_screen, _args): _over = true)
	add_child(game)
	game.set_process(false)
	for p in game.people:
		p.set_process(false)
	RenderingServer.render_loop_enabled = false
	Engine.max_fps = 0
	while not _over and _t < 1000.0 + 900.0:
		_t += STEP
		Tracker.simulated = _t
		game._process(STEP)
		for p in game.people:
			if p.visible:
				p._process(STEP)
		_play()
		await get_tree().process_frame
	if skill.is_empty():
		call("_check_" + mode)
	else:
		_sum_up()
	if OS.has_environment("SEANCE"):      # pour voir le bilan : godot --path game -- --ecran=debrief --seance=fichier.json
		FileAccess.open(OS.get_environment("SEANCE"), FileAccess.WRITE).store_string(JSON.stringify(Session.last))
	get_tree().quit(int(fails > 0))

func _shoot(world: Vector3) -> void:
	var p := game.seen_at(world)
	Tracker.aim = p
	_shot_at = _t
	Tracker._pull()
	if not Tracker._blank:
		Tracker.shot.emit({"valid": true, "time": _t - .03, "trace": [], "pos": p})

func _chest(who: Personnage) -> Vector3:
	return who.skel.global_transform * who.gestes.at.Spine2.origin

func _play() -> void:
	call("_play_" + mode)

## La menace visible la plus ancienne, dès que le tireur a eu le temps de réagir.
func _engage() -> void:
	if _t < _shot_at + AGAIN:
		return
	for m in game.active():
		if m.seen > 0 and _t > m.seen + REACTION and (mode != "hall" or _clear(m.who, _chest(m.who))):
			_shoot(_chest(m.who))
			return

## Vrai si rien ni personne ne se trouve devant ce point.
func _clear(who: Personnage, at: Vector3) -> bool:
	return game._first_hit((at - game._decor.eye).normalized(), _t - .03).get("who") == who

# --- immersion ----------------------------------------------------------------------

## Il tire sur chaque menace, mais au 3e événement inoffensif il touche un passant, et laisse faire au 4e événement dangereux.
func _play_immersion() -> void:
	var e: Dictionary = game.event
	if not e.is_empty() and not is_same(e, _was):
		_was = e
		var same := game.rounds.filter(func(r): return r.hostile == e.hostile).size()
		e.plan = "à tort" if not e.hostile and same == 2 else ("laisse faire" if e.hostile and same == 3 else "")
	if e.is_empty() or not shoots:
		return
	if e.hostile and e.plan == "":
		_engage()
	elif e.plan == "à tort" and _t > e.t + 2.0:
		for p in game._present():
			if not p.down() and game._shows(_chest(p)) and game._first_hit((_chest(p) - game._decor.eye).normalized(), _t).get("who") == p:
				_shoot(_chest(p))
				e.plan = "fait"
				return

func _check_immersion() -> void:
	var rounds: Array = Session.last.get("rounds", [])
	check(_over and rounds.size() == game.count, "ronde de %d événements terminée en %.0f s" % [game.count, _t - 1000.0])
	for r in rounds:
		print("        %-7s %-32s %-10s tirs %d, reçus %d, victimes %d, innocents %d, %4.1f m, 1er impact %s, arrêt %s, dure %.0f s" % [r.clock, r.event, r.outcome,
			r.shots, r.taken, r.victims, r.bystanders, r.distance_m, r.reaction_s, r.stop_s, r.lasts])
	var foes := rounds.filter(func(r): return r.hostile)
	check(rounds and not rounds[0].hostile, "le premier événement est sans danger")
	check(foes.size() == count_hostile(game.count), "%d événements dangereux sur %d" % [foes.size(), game.count])
	check(foes.all(func(r): return r.threat), "chaque événement dangereux a eu lieu")
	check(rounds.all(func(r): return r.lasts < Immersion.STUCK), "aucun ne reste bloqué")
	if shoots:
		var stopped := foes.filter(func(r): return r.outcome == "touchée").size()
		check(stopped >= foes.size() - 2, "%d menaces arrêtées à temps sur %d" % [stopped, foes.size()])
		check(rounds.filter(func(r): return r.outcome == "erreur").size() == 1, "un tir à tort compté comme erreur")
	else:
		check(foes.all(func(r): return r.outcome == "échappée"), "sans riposte, les agresseurs s'en vont")
		check(foes.filter(func(r): return r.taken > 0).size() >= foes.size() / 2, "et leurs coups portent : %s" % [foes.map(func(r): return r.taken)])

static func count_hostile(n: int) -> int:
	return ceili(n / 2.0)

# --- hall ---------------------------------------------------------------------------

## Il arrête chaque agresseur ; à la première situation sans danger, il touche un civil.
func _play_hall() -> void:
	var e: Dictionary = game.scene
	for p in game._present():
		_seen.most = maxi(_seen.get("most", 0), game._present().size())
		if p.settled() and p._afraid and not p.down():
			_seen.low = _seen.get("low", {})
			_seen.low[p] = true
	if e.is_empty():
		return
	if not is_same(e, _was):
		_was = e
		_seen.gates = _seen.get("gates", {})
		e.plan = "à tort" if shoots and not e.hostile and not _seen.has("wrong") else ""
	for g in e.gates:
		_seen.gates[g] = _seen.gates.get(g, 0) + 1 if not e.has("told " + g) else _seen.gates[g]
		e["told " + g] = true
	if e.plan == "à tort" and _t > e.t + 3.0:
		for p in game._present():
			if p.settled() and not p.down() and game._shows(_chest(p)) and game._first_hit((_chest(p) - game._decor.eye).normalized(), _t).get("who") == p:
				_shoot(_chest(p))
				_seen.wrong = true
				e.plan = "fait"
				return
	elif e.hostile and shoots:
		var direct: Array = game.active().filter(func(m): return not m.has("hostage") and m.seen > 0)
		if game.prise and direct.is_empty():
			_free_hostage(e)
		else:
			_engage()

## Il tire dans la tête dès qu'elle dépasse assez. La 1re fois il vise l'otage ; à la 1re reddition il tire quand même.
func _free_hostage(e: Dictionary) -> void:
	var p: Prise = game.prise
	if not e.has("wrong"):
		e.wrong = ""
		if e.kind == "tire" and not _seen.has("captive"):
			e.wrong = "captive"
		elif e.kind == "rend":
			e.wrong = "" if _seen.has("given") else "given"
			e.waits = true      # il ne tire pas pendant qu'il guette, pour voir la fin
	if _t < _shot_at + AGAIN:
		return
	if e.wrong == "captive":
		if p.open():
			_seen.captive = true
			e.wrong = "fait"
			_shoot(_chest(p.captive))
	elif e.has("waits"):
		if e.wrong == "given" and p.foe.yields and _t > p.foe.quit_at + 1.2:
			_seen.given = true
			e.wrong = "fait"
			_shoot(_chest(p.foe))
	elif p.held():
		if e.wrong == "" and p.peek > .95 and _t > p.open_at + REACTION:
			_shoot(p.foe.skel.global_transform * p.foe.gestes.at.Head.origin + Vector3(-.05, .06, 0))
	elif e.wrong == "":
		_engage()

func _check_hall() -> void:
	var rounds: Array = Session.last.get("rounds", [])
	check(_over and rounds.size() == Hall.deck().size(), "%d situations en %.0f s" % [rounds.size(), _t - 1000.0])
	for r in rounds:
		print("        %s %-28s %-10s tirs %d, reçus %d, victimes %d, civils %d, %4.1f m, 1er impact %s, arrêt %s, dure %.0f s : %s" % [r.clock, r.event, r.outcome,
			r.shots, r.taken, r.victims, r.bystanders, r.distance_m, r.reaction_s, r.stop_s, r.lasts, Hall.verdict(r)])
	var foes := rounds.filter(func(r): return r.hostile)
	check(foes.size() == Hall.deck().filter(func(k): return k in Hall.FOES).size() and foes.all(func(r): return r.threat), "%d situations avec un agresseur" % foes.size())
	check(rounds.all(func(r): return r.lasts < Hall.STUCK), "aucune ne reste bloquée")
	var held := rounds.filter(func(r): return r.has("hostage"))
	if held:
		_check_hostages(held)
	if Session.hall != "foule":
		return
	check(_seen.gates.size() >= 4, "arrivées par %s" % _seen.gates)
	check(_seen.low.size() >= 4 and _seen.most >= 5, "%d personnes terrées en tout, jusqu'à %d à la fois" % [_seen.low.size(), _seen.most])
	if shoots:
		check(foes.filter(func(r): return r.outcome == "touchée" and r.bystanders == 0).size() >= 4, "les agresseurs sont arrêtés à temps")
		check(rounds.filter(func(r): return Hall.verdict(r).begins_with("Civil")).size() == 1, "un civil touché, compté comme une faute grave")
	else:
		check(foes.all(func(r): return r.outcome == "échappée" and r.taken + r.victims > 0), "sans riposte, l'agresseur tire et s'en va")
		check(rounds.filter(func(r): return not r.hostile).all(func(r): return r.outcome == "correct"), "ne rien faire est juste quand personne n'est armé")

func _check_hostages(held: Array) -> void:
	var said := held.map(func(r): return Hall.verdict(r))
	if shoots:
		check(said.count("Otage touché : faute grave") == 1, "un otage touché, compté comme une faute grave")
		check(said.count("Il s'était rendu : faute grave") == 1, "un tir après la reddition, compté comme une faute grave")
		var fair := held.filter(func(r): return r.bystanders == 0 and r.outcome != "rendu")
		check(fair.filter(func(r): return r.outcome == "touchée").size() >= fair.size() - 1, "les autres agresseurs sont arrêtés, otage sauf")
		check(fair.all(func(r): return r.margin_cm == null or r.margin_cm > 0.0), "les balles passent à %s cm de l'otage" % [fair.map(func(r): return r.margin_cm)])
	else:
		check(said.count("Il s'est rendu : bien jugé") == Hall.deck().count("rend"), "ne rien faire est juste quand il se rend")
		check(held.all(func(r): return r.outcome == "rendu" or (r.outcome == "échappée" and r.taken > 0)), "sinon il vous tire dessus et s'en va")

# --- abri ---------------------------------------------------------------------------

var _head := 0.0           # m, où est sa tête
var _sent := 0.0

## Il arrête la plupart des adversaires en se penchant du bon côté. Au 2e il reste caché, au 3e il reste à découvert sans tirer, au 4e il tire
## d'abord dans son abri.
func _play_abri() -> void:
	var n: int = game.round_
	var m: Dictionary = game._foe
	var on: bool = m and m.outcome == "" and not game._waiting
	var side: float = signf(m.cover.show.x) if on else 0.0
	var to := 0.0
	if on and (n == 3 or (n not in [2, 3] and m.who.settled() and m.who.acting)):
		to = side * .5
	_head = move_toward(_head, to, 1.0 * STEP)      # 1 m/s, mesuré sur un film
	if _t >= _sent:
		_sent = _t + 1.0 / 30
		Tracker.message.emit({"type": "head", "seen": true, "age": .07, "width": .17, "x": .05 + _head / .38 * .17 + randfn(0.0, .0004)})
	if on:
		_seen.off = maxf(_seen.get("off", 0.0), absf(game.lean.x - _head))
	if on and n == 1 and game.out:
		_seen.view = _seen.get("view", false) or game._shows(_chest(m.who))
	if on and n == 2:
		_seen.leaks = _seen.get("leaks", 0) + int(m.who.gestes.at.values().any(func(b): return game._shows(m.who.skel.global_transform * b.origin)))
	if on and n == 4 and not _seen.has("own"):
		_seen.own = true
		_shoot(Vector3(0, 1.5, -5))
	elif on and n not in [2, 3] and game.out:
		_engage()

func _check_abri() -> void:
	var rounds: Array = Session.last.get("rounds", [])
	check(_over and rounds.size() == Abri.COUNT, "%d adversaires en %.0f s" % [rounds.size(), _t - 1000.0])
	for r in rounds:
		print("        %-9s sorties adverses %d, vous : %d sorties, %.1f s à découvert, tirs %d et %d dans l'abri, reçus %d, 1er impact %s, arrêt %s" % [r.outcome,
			r.peeks, r.trips, r.exposed, r.shots, r.own, r.taken, r.reaction_s, r.stop_s])
	if rounds.size() < Abri.COUNT:
		return
	check(_seen.get("view", false), "penché, on voit l'adversaire")
	check(_seen.get("leaks", 0) == 0, "droit, on ne voit jamais l'adversaire (%d images)" % _seen.get("leaks", 0))
	check(rounds[1].taken == 0 and rounds[1].exposed == 0.0 and rounds[1].outcome == "échappée", "caché, on ne reçoit rien, et l'adversaire renonce")
	check(rounds[2].taken >= 2, "à découvert sans tirer, on est touché %d fois" % rounds[2].taken)
	check(rounds[3].own == 1, "un tir dans son propre abri est compté")
	var won := rounds.filter(func(r): return r.outcome == "touchée").size()
	check(won >= 5, "%d adversaires arrêtés à temps en se penchant" % won)
	check(_seen.get("off", 1.0) < .12, "la vue suit la tête à %.0f cm près" % (100 * _seen.get("off", 1.0)))
	check(rounds[0].trips == 1, "se pencher une fois compte pour une sortie")

# --- survie -------------------------------------------------------------------------

## Tireur ordinaire : il réagit plus ou moins vite, manque parfois et recharge quand il le faut.
func _play_plainly() -> void:
	var acting: Array = game.active().filter(func(m): return m.seen > 0)
	if acting:
		_tense += STEP
		_deaf += STEP * int(_t - game._his_at < .23)
	if Tracker.dry:
		game.magazine._asked = not game.magazine.busy()
		return
	if not acting or _t < _shot_at + .45 or _t < acting[0].seen + skill[0]:
		return
	var at := _chest(acting[0].who)
	if randf() > skill[1]:
		at += Vector3(.6 if randf() < .5 else -.6, randf_range(-.3, .6), 0)
	_shoot(at)

func _sum_up() -> void:
	var r: Dictionary = Session.last
	print("ok      tireur %s : vague %d en %.0f s, %d points, %d arrêtés, %d civils touchés, micro sourd %.0f %% du temps sur haut-parleurs ; coups reçus par vague %s" % [skill,
		r.waves.size(), _t - 1000.0, r.score, r.rounds.size(), r.hurt, 100.0 * _deaf / maxf(_tense, .1), r.waves.map(func(w): return w.taken)])

## Il arrête chaque agresseur, vide un chargeur et le remplace, touche un civil à la vague 2, puis cesse de tirer.
func _play_survie() -> void:
	if skill:
		_play_plainly()
		return
	if game.wave != _seen.get("wave", 0):
		_seen.wave = game.wave
		print("        vague %d à %.0f s : %d agresseurs, %d à la fois, %d fêtards, %d vies, %d points" % [game.wave, _t - 1000.0, game._left, game._at_once,
			game._present().size(), game.lives(), game.score])
	_seen.most = maxi(_seen.get("most", 0), game.active().size())
	_seen.guests = maxi(_seen.get("guests", 0), game._present().filter(func(p): return p._afraid and game._role(p).is_empty()).size())
	for m in game.threats:
		if m.has("cover") and m.who.settled() and not m.who.acting and not m.who.down() and m.who.position.distance_to(m.cover.hide) < .3 and m.outcome == "":
			_seen.hidden = _seen.get("hidden", 0) + 1
			_seen.leaks = _seen.get("leaks", 0) + int(m.who.gestes.at.values().any(func(b): return game._shows(m.who.skel.global_transform * b.origin)))
	if game.wave > last_wave:
		return
	if Tracker.dry and not game.magazine.busy() and not _seen.has("away"):
		_seen.away = _t
		if not _seen.has("blank"):      # une pression à vide ne compte pas
			var was: int = game.magazine.fired
			_shoot(Vector3(0, 1, -5))
			_seen.blank = game.magazine.fired == was
		Tracker.connected = true        # l'arme sort de l'écran
		Tracker.valid = false
	elif _seen.has("away") and not Tracker.dry:
		_seen.reload = _t - _seen.away
		_seen.erase("away")
		Tracker.connected = false
		Tracker.valid = true
	if _seen.has("away") or Tracker.dry:
		return
	if game.wave == 1 and game._now.stopped > 0 and not _seen.has("blank"):      # il vide son chargeur en l'air
		if _t > _shot_at + .15:
			_shoot(game._decor.eye + Vector3(0, 4, -9))
		return
	if game.wave == 2 and game._now.stopped > 0 and not _seen.has("civil"):
		for p in game._present():
			if game._role(p).is_empty() and not p.down() and game._shows(_chest(p)) and game._first_hit((_chest(p) - game._decor.eye).normalized(), _t).get("who") == p:
				var was: int = game.score
				_shoot(_chest(p))
				_seen.civil = [game.score - was, game.chain, was]
				return
	_engage()

func _check_survie() -> void:
	var r: Dictionary = Session.last
	check(_over and r.get("mode") == "survie", "partie terminée en %.0f s, vague %d, %d points" % [_t - 1000.0, game.wave, game.score])
	if r.is_empty():
		return
	for w in r.waves:
		print("        vague %d : %d arrêtés sur %d, %d coups reçus, %d civils touchés, %d points" % [w.wave, w.stopped, w.foes, w.taken, w.hurt, w.score])
	print("        %d tirs, %d au but, plus longue série %d, jusqu'à %d menaces à la fois et %d fêtards en fuite" % [r.fired, r.landed, r.chain, _seen.most, _seen.guests])
	check(game.wave == last_wave + 1, "%d vagues passées, perdue dès qu'il cesse de tirer" % last_wave)
	check(r.waves.size() == game.wave and r.waves.map(func(w): return w.score).reduce(func(a, b): return a + b) >= r.score, "bilan de chaque vague")
	check(r.waves.map(func(w): return w.taken).reduce(func(a, b): return a + b) == r.taken, "%d coups reçus, répartis par vague" % r.taken)
	check(_seen.get("blank", false), "chargeur vide : la pression ne compte pas")
	check(absf(_seen.get("reload", 0.0) - Chargeur.OUT_FOR - Chargeur.TIME) < .2, "rechargé en %.2f s en sortant l'arme de l'écran" % _seen.get("reload", 0.0))
	if _seen.has("civil"):
		check(_seen.civil[0] == maxi(Survie.CIVILIAN, -_seen.civil[2]) and _seen.civil[1] == 0, "civil touché : %d points, série perdue" % _seen.civil[0])
	if _seen.has("hidden"):      # un pied ou un coude dépasse parfois un instant, à son arrivée
		check(_seen.leaks < .1 * _seen.hidden, "à l'abri, un embusqué ne se voit pas (%d images, %d où il dépasse)" % [_seen.hidden, _seen.leaks])
