extends Control
## Un tireur automatique joue une séance complète et vérifie chaque issue (environ 50 s). Pas en --headless : la silhouette
## n'y est pas chargée.
## godot --path game res://essais/seances.tscn -- decision [zones] [lieu]      (ou assaut [zones] [lieu] [niveau])

const DECISION := ["torse", "deux impacts", "jambe puis torse", "à côté", "trop tôt", "annoncé en retard"]
const ASSAUT := ["torse", "deux impacts", "tête", "à côté", "trop tôt", "trois impacts", "tir de trop"]
const WANT := {"torse": "touchée", "tête": "touchée", "deux impacts": "touchée", "trois impacts": "touchée", "jambe puis torse": "touchée",
	"à côté": "manquée", "trop tôt": "anticipé", "annoncé en retard": "touchée", "tir de trop": "touchée", "à tort": "erreur", "rien": "correct",
	"passant touché": "erreur"}
## Séance « zones » : impacts requis au thorax, zones touchées l'une après l'autre, issue et manière attendues.
const ZONES := {
	"decision": {"main armée": [3, ["main"], "touchée", "désarmé"], "bassin puis thorax": [1, ["bassin", "thorax"], "touchée", "arrêté"],
		"deux jambes": [1, ["jambe", "jambe"], "manquée", ""], "ventre": [1, ["ventre", "ventre"], "touchée", "arrêté"],
		"main armée puis thorax": [1, ["main", "thorax"], "touchée", "désarmé"], "bras d'appui puis thorax": [1, ["appui", "thorax"], "touchée", "arrêté"]},
	"assaut": {"main armée": [3, ["main"], "touchée", "désarmé"], "bassin": [3, ["bassin"], "touchée", "arrêté"],
		"deux jambes": [3, ["jambe", "jambe"], "touchée", "arrêté"], "ventre": [1, ["ventre", "ventre"], "touchée", "arrêté"],
		"une jambe": [3, ["jambe"], "manquée", ""], "main armée puis thorax": [1, ["main", "thorax"], "touchée", "désarmé"],
		"deux jambes puis thorax": [1, ["jambe", "jambe", "thorax"], "touchée", "arrêté"]}}
## Une zone se vise entre deux os.
const AIM := {"main": ["RForearm", "RHand"], "appui": ["LForearm", "LHand"], "tête": ["Head", "Head"], "thorax": ["Spine2", "Neck"],
	"ventre": ["Pelvis", "Spine1"], "bassin": ["LThigh", "RThigh"], "jambe": ["RThigh", "RFoot"]}
var game: Stand3D
var mode := "decision"
var zones := false
var plans: Array
var step := {}
var seen := {"menace": 0, "autre": 0}
var expected: Array = []
var fails := 0
var capture := ""
var needed: Array = []     # impacts requis, tels que le jeu les a choisis
var rush := []             # couteau visible puis contact : durée mesurée, durée prévue
var ends: Array = []       # à la fin de chaque manche : tombé, à genoux, objet lâché
var retaken: Array = []    # plans où un objet lâché est remonté
var misread: Array = []    # plans où l'écran n'annonce pas la bonne issue

func check(ok: bool, what: String) -> void:
	print(("ok      " if ok else "ECHEC   ") + what)
	fails += int(not ok)

func _ready() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	Session.level = "reel"      # sauf demande contraire
	for a in OS.get_cmdline_user_args():
		if a in ["decision", "assaut"]:
			mode = a
		elif a in Decor.PLACES:
			Session.place = a
		elif a in Assaut.LEVELS:
			Session.level = a
		elif a == "zones":
			zones = true
	plans = ZONES[mode].keys() if zones else (DECISION if mode == "decision" else ASSAUT)
	Session.keep_files = false
	Session.volume = 0.0
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2i(320, 180)
	game = load("res://scripts/%s.gd" % mode).new()
	game.set_anchors_preset(PRESET_FULL_RECT)
	game.connect("goto", _done)
	add_child(game)

func _shoot(world: Vector3, age := 0.03) -> void:
	var d: Vector3 = game._cam.basis.inverse() * (world - game._decor.eye)
	var p := Vector2(d.x / -d.z / (game._tan * game._aspect()), -d.y / -d.z / game._tan) * 0.5 + Vector2(.5, .5)
	Tracker.bang.emit()
	Tracker.shot.emit({"valid": true, "time": Tracker.now() - age, "trace": [], "pos": p})

func _part(bone: String, up := 0.0, who: Personnage = game.person) -> Vector3:
	return who.skel.global_transform * (who.gestes.at[bone].origin + Vector3(0, up, 0))

## Torse d'un passant que ni le décor ni la personne à juger ne cachent ; INF s'il n'y en a pas.
func _bystander() -> Vector3:
	var eye: Vector3 = game._decor.eye
	for p in game._crowd.present():
		var at := _part("Spine2", 0.0, p)
		var to := at - eye
		if absf(at.x) < -at.z * game._tan * game._aspect() * .95 and game._decor.reach(to) > to.length() \
				and game.person.hit(eye, to.normalized(), Tracker.now()).is_empty():
			return at
	return Vector3.INF

func _scared() -> bool:
	return game._crowd.present().all(func(p): return p.fear_at < INF)

## Tire dès qu'un point pris au hasard entre les deux os touche bien la zone voulue ; la suivante après un temps.
func _touch(zone: String) -> void:
	var at := _part(AIM[zone][0]).lerp(_part(AIM[zone][1]), randf())
	var h := game.person.hit(game._decor.eye, (at - game._decor.eye).normalized(), Tracker.now())
	if h.get("zone") == zone or (h.get("zone") == "bras" and h.part == "main" and zone == ("main" if h.armed else "appui")):
		_shoot(at, 0.0)
		step.n += 1
		step.at = Tracker.now() - game.cur.seen + (0.6 if game.cur.stopped_at > 0 else 0.35)
	elif zone == "appui" and Tracker.now() - game.cur.seen > step.at + 0.5:      # cachée derrière l'arme : tant pis pour elle
		step.n += 1

## Un objet lâché tombe et reste au sol, quoi qu'il arrive ensuite à son porteur. Contrôlé à chaque image.
func _watch_dropped() -> void:
	var p := game.person
	if step.low == INF and Tracker.now() < p._drop_at:
		return
	var y: float = p.held[p.item].global_position.y
	if y > step.low + .1 and step.plan not in retaken:      # un petit rebond est permis
		retaken.append(step.plan)
	step.low = minf(step.low, y)

func _process(_d: float) -> void:
	if game == null:
		return
	var t := Tracker.now()
	if game.cur.is_empty():
		if not step.is_empty():
			ends.append([game.person.down(), game.person.kneel_at < INF, game.person._drop_at < t])
		step = {}
		game.next_at = minf(game.next_at, t + 0.1)
		return
	if step.is_empty():
		var kind: String = "menace" if game.cur.threat else "autre"
		step = {"n": 0, "at": 0.4, "low": INF, "plan": plans[seen.menace] if kind == "menace" else ("à tort" if seen.autre == 0 else "rien")}
		seen[kind] += 1
		expected.append(step.plan)
		if game.cur.threat:
			needed.append(game.person.resist)
		game.person.resist = ZONES[mode][step.plan][0] if step.plan in ZONES[mode] else {"deux impacts": 2, "trois impacts": 3}.get(step.plan, 1)
		step.fires_in = game.cur.get("fires_in", 0.0)
		if mode == "decision":
			game.person.act_at = t + 0.3
		else:
			game._wait = 0.0
	if game.person.held.has(game.person.item) and game.person.held[game.person.item].visible:
		_watch_dropped()
	var c: Dictionary = game.cur
	if c.outcome == "touchée" and not step.has("said"):
		step.said = game.feedback.text
		if not step.said.to_lower().contains(game.person.how):
			misread.append("%s, « %s »" % [step.plan, step.said])
	var since: float = t - c.seen if c.seen > 0 else -1.0
	var ready: bool = since > step.at
	match step.plan:
		"torse", "deux impacts", "trois impacts", "tir de trop":
			var shots: int = {"deux impacts": 2, "trois impacts": 3}.get(step.plan, 1)
			if step.n < shots and ready:
				_next(0.35)
				_shoot(_part("Spine2"))
			elif step.plan == "tir de trop" and step.n == 1 and c.stopped_at > 0 and t > c.stopped_at + 1.0:
				_next(0.0)
				_shoot(_part("Spine2"))
		"tête":
			if step.n == 0 and ready:
				_next(0.0)
				_shoot(_part("Head", .1))
		"jambe puis torse":
			if step.n < 2 and ready:
				_shoot(_part("RCalf" if step.n == 0 else "Spine2"))
				_next(0.4)
		"à côté":
			if step.n == 0 and ready:
				_next(0.0)
				_shoot(_part("Head", .8))
			elif c.struck_at > 0:
				_time_rush()
		"trop tôt":
			if step.n == 0 and game.person.act_at < INF and t > game.person.act_at + 0.1:
				_next(0.0)
				_shoot(_part("Spine2"))
		"annoncé en retard":
			if step.n == 0 and c.struck_at > 0 and t - c.struck_at > 0.04:
				if game._crowd:
					check(_scared(), "le tir adverse effraie les passants")
				_next(0.0)
				_shoot(_part("Spine2"), 0.12)
		"à tort":
			if step.n == 0 and game.person.act_at < INF and t > game.person.act_at + 0.2:
				_next(0.0)
				_shoot(_part("Spine2"))
		"rien":
			if game._crowd and "passant touché" not in expected and t > c.start + 1.0 and _bystander() != Vector3.INF:
				step.plan = "passant touché"
				expected[-1] = step.plan
				_shoot(_bystander())
				var there: Array = game._crowd.present()
				check(there.filter(func(p): return p.down()).size() == 1 and _scared(), "un passant touché s'effondre, %d autre(s) prennent peur" % (there.size() - 1))
		"passant touché":
			pass
		_:
			var goals: Array = ZONES[mode][step.plan][1]
			if step.n < goals.size() and ready:
				_touch(goals[step.n])
			elif c.struck_at > 0:
				if mode == "assaut":
					_time_rush()
				elif step.plan == "deux jambes":
					rush = [c.struck_at - c.seen, step.fires_in]

## Temps entre le couteau visible et le contact, comparé au temps prévu pour une course sans blessure.
func _time_rush() -> void:
	var p := game.person
	var c := game.cur
	if mode == "assaut" and rush.is_empty():
		rush = [c.struck_at - c.seen, Assaut.time_left(game.level, c.dist, Personnage.RUN_SPEED[Personnage.RUN][p._sex] * clampf(p.speed, .9, 1.1))]

func _next(wait: float) -> void:
	step.n += 1
	step.at += wait

func _done(screen: String, _args: Dictionary) -> void:
	var rounds: Array = Session.last.rounds
	check(screen == "debrief" and rounds.size() == game.count, "séance de %d manches enregistrée" % game.count)
	for i in expected.size():
		var r: Dictionary = rounds[i]
		var plan: String = expected[i]
		var wanted: Array = ZONES[mode][plan].slice(2) if plan in ZONES[mode] else [WANT[plan], "arrêté" if WANT[plan] == "touchée" else ""]
		check([r.outcome, r.how] == wanted, "%s (%s%s, %s m) : %s%s, zone %s, 1er impact %s, arrêt %s" % [plan, r.item, ", hésite" if r.hesitation else "",
			r.distance_m, r.outcome, " (%s)" % r.how if r.how else "", r.zone, r.reaction_s, r.stop_s])
		if r.has("bystanders") and r.bystanders != int(plan == "passant touché"):
			check(false, "  %d passant(s) touché(s)" % r.bystanders)
		if plan in ["torse", "tête"]:
			check(r.reaction_s != null and absf(r.reaction_s - 0.4) < 0.12 and r.stop_s == r.reaction_s, "  réaction mesurée depuis l'arme visible")
		if plan in ["deux impacts", "trois impacts"]:
			check(r.stop_s != null and r.stop_s > r.reaction_s + 0.25 and r.needed == r.shots, "  arrêté seulement au dernier impact")
		if plan in ["tir de trop", "main armée puis thorax", "deux jambes puis thorax"]:
			check(r.shot_list[-1].extra and not r.shot_list[0].extra, "  tir après l'arrêt compté comme de trop")
			check(ends[i][0], "  et il tombe")
		if plan in ["main armée", "deux jambes", "bassin"]:
			check(ends[i] == [plan == "bassin", plan == "deux jambes", mode == "assaut" or plan == "main armée"], "  à la fin : tombé, à genoux, objet lâché = %s" % [ends[i]])
		if plan == "ventre":
			check(r.shots == 2 and r.stop_s > r.reaction_s + 0.25, "  deux impacts au ventre valent un impact au thorax")
	if game._crowd:
		check("passant touché" in expected, "tir perdu sur un passant essayé")
	check(retaken.is_empty(), "un objet lâché reste au sol%s" % ("" if retaken.is_empty() else ", sauf : %s" % [retaken]))
	check(misread.is_empty(), "l'écran annonce la bonne issue%s" % ("" if misread.is_empty() else ", sauf : %s" % [misread]))
	if zones:
		var late: float = rush[0] - rush[1]
		check(late > 1.0 and late < 1.6 if mode == "decision" else rush[0] > 1.3 * rush[1],
			"blessé à la jambe, il tire ou arrive plus tard : %.2f s au lieu de %.2f s" % rush)
	elif mode == "assaut":
		_check_level(rounds)
		await _check_debrief()
	get_tree().quit(int(fails > 0))

func _check_level(rounds: Array) -> void:
	var l: Dictionary = game.level
	check(Session.last.level == Session.level and Session.last.place == Session.place, "niveau et lieu enregistrés : %s, %s" % [l.name, Session.place])
	var start: float = l.start
	var ok := true
	for r in rounds:
		ok = ok and r.distance_m == start
		start = clampf(start + {"touchée": -1.0, "manquée": 1.0}.get(r.outcome, 0.0), l.near, l.far)
	check(ok, "la distance s'adapte : %s" % [rounds.map(func(r): return r.distance_m)])
	for way in [["touchée", l.near], ["manquée", l.far]]:
		for i in 12:
			game.cur = {"threat": true, "outcome": way[0], "drawn": null, "stop_m": 2.0}
			game._extra()
		check(game.start_m == way[1], "après douze issues « %s », départ à %d m" % way)
	game.cur = {}
	check(needed.min() >= 1 and needed.max() <= l.hits, "impacts requis au torse, %d au plus : %s" % [l.hits, needed])
	check(absf(rush[0] - rush[1]) < 0.3, "couteau visible %.2f s avant le contact, %.2f s prévues" % rush)

func _debrief(result: Dictionary) -> Control:
	Session.last = result
	var d: Control = load("res://scripts/debrief.gd").new()
	d.size = size
	add_child(d)
	return d

## Titres des boutons du bilan, une fois dessiné.
func _titles(result: Dictionary) -> Array:
	var d := _debrief(result)
	for k in 3:
		await get_tree().process_frame
	var titles := d.find_children("*", "Button", true, false).map(func(b): return b.text)
	d.free()
	return titles

func _press_enter() -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = KEY_ENTER
		e.pressed = down
		Input.parse_input_event(e)
	await get_tree().create_timer(.2).timeout

## Le bilan conseille le bon niveau, et ses boutons restent inactifs la première seconde.
func _check_debrief() -> void:
	var levels: Array = Assaut.LEVELS.keys()
	var i := levels.find(Session.level)
	var r: Dictionary = Session.last.duplicate(true)
	check(await _titles(r) == ["Recommencer"], "tir à tort : même niveau conseillé")
	for x in r.rounds:
		if x.outcome == "erreur":
			x.outcome = "correct"
	check(("suivant" in (await _titles(r))[-1]) == (i + 1 < levels.size()), "cinq attaques arrêtées : niveau suivant conseillé, s'il existe")
	var stopped := 0
	for x in r.rounds:
		stopped += int(x.outcome == "touchée")
		if x.outcome == "touchée" and stopped > 1:
			x.outcome = "manquée"
	check(("précédent" in (await _titles(r))[-1]) == (i > 0), "une seule attaque arrêtée : niveau précédent conseillé, s'il existe")
	var went := []
	_debrief(r).connect("goto", func(screen, _args): went.append([screen, Session.level]))
	await _press_enter()
	var early := went.size()
	await get_tree().create_timer(1.0).timeout
	await _press_enter()
	check(early == 0 and went == [["assaut", levels[maxi(i - 1, 0)]]], "boutons inactifs une seconde, puis Entrée lance le niveau conseillé")
	for k in ["level", "place"]:
		r.erase(k)
	check(await _titles(r) == ["Recommencer"], "bilan d'une séance d'avant les niveaux")
