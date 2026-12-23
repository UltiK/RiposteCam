extends Control
## Joue une séance Décision complète avec un tireur automatique et vérifie chaque issue.
## godot --path game res://essais/decision.tscn   (pas en --headless : la silhouette n'y est pas chargée)

const PLAN := {"arme": ["torse", "jambe puis torse", "à côté", "trop tôt", "annoncé en retard", "tête"]}
var game: Control
var step := {}
var count := {"arme": 0, "autre": 0}
var expected: Array = []
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("ok      " if ok else "ECHEC   ") + what)
	fails += int(not ok)

func _ready() -> void:
	Session.keep_files = false
	Session.volume = 0.0
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2i(320, 180)
	game = load("res://scripts/decision.gd").new()
	game.set_anchors_preset(PRESET_FULL_RECT)
	game.connect("goto", _done)
	add_child(game)

func _shoot(world: Vector3, age := 0.03) -> void:
	var d: Vector3 = game._cam.basis.inverse() * (world - game.EYE)
	var p := Vector2(d.x / -d.z / (game._tan * game._aspect()), -d.y / -d.z / game._tan) * 0.5 + Vector2(.5, .5)
	Tracker.shot.emit({"valid": true, "time": Tracker.now() - age, "trace": [], "pos": p})

func _part(bone: String, up := 0.0) -> Vector3:
	return game.person.skel.global_transform * (game.person.gestes.at[bone].origin + Vector3(0, up, 0))

func _process(_d: float) -> void:
	if game == null:
		return
	var t := Tracker.now()
	if game.cur.is_empty():
		step = {}
		game.next_at = minf(game.next_at, t + 0.1)
		return
	if step.is_empty():
		var kind: String = "arme" if game.cur.threat else "autre"
		step = {"n": 0, "plan": PLAN.arme[count.arme] if kind == "arme" else ("à tort" if count.autre == 0 else "rien")}
		count[kind] += 1
		expected.append(step.plan)
		game.person.act_at = t + 0.3
	var c: Dictionary = game.cur
	var since: float = t - c.seen if c.seen > 0 else -1.0
	match step.plan:
		"torse":
			if step.n == 0 and since > 0.43: _once(); _shoot(_part("Spine2"))
		"tête":
			if step.n == 0 and since > 0.43: _once(); _shoot(_part("Head", .1))
		"jambe puis torse":
			if step.n == 0 and since > 0.4: _once(); _shoot(_part("RCalf"))
			elif step.n == 1 and since > 0.8: _once(); _shoot(_part("Spine2"))
		"à côté":
			if step.n == 0 and since > 0.4: _once(); _shoot(_part("Head", .6))
		"trop tôt":
			if step.n == 0 and t > game.person.act_at + 0.1: _once(); _shoot(_part("Spine2"))
		"annoncé en retard":
			if step.n == 0 and c.enemy_at > 0 and t - c.enemy_at > 0.04: _once(); _shoot(_part("Spine2"), 0.12)
		"à tort":
			if step.n == 0 and t > game.person.act_at + 0.2: _once(); _shoot(_part("Spine2"))

func _once() -> void:
	step.n += 1

func _done(screen: String, _args: Dictionary) -> void:
	check(screen == "debrief" and Session.last.rounds.size() == 12, "séance de 12 manches enregistrée")
	var want := {"torse": "touchée", "tête": "touchée", "jambe puis torse": "touchée", "à côté": "manquée", "trop tôt": "anticipé",
		"annoncé en retard": "touchée", "à tort": "erreur", "rien": "correct"}
	for i in expected.size():
		var r: Dictionary = Session.last.rounds[i]
		var zone_ok: bool = r.outcome != "touchée" or r.zone == ("tête" if expected[i] == "tête" else "torse")
		check(r.outcome == want[expected[i]] and zone_ok, "%s (%s%s) : %s %s %s" % [expected[i], r.item, ", hésite" if r.hesitation else "", r.outcome, r.zone, r.reaction_s])
		if expected[i] in ["torse", "tête"]:
			check(r.reaction_s != null and absf(r.reaction_s - 0.4) < 0.12, "réaction mesurée depuis l'arme visible")
	get_tree().quit(int(fails > 0))
