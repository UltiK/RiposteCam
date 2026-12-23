extends Control
## Un tireur automatique joue une séance complète et vérifie chaque issue (environ 50 s). Pas en --headless : la silhouette
## n'y est pas chargée.
## godot --path game res://essais/seances.tscn -- decision [lieu]      (ou assaut)

const DECISION := ["torse", "deux impacts", "jambe puis torse", "à côté", "trop tôt", "annoncé en retard"]
const ASSAUT := ["torse", "deux impacts", "tête", "à côté", "trop tôt", "trois impacts", "tir de trop"]
const WANT := {"torse": "touchée", "tête": "touchée", "deux impacts": "touchée", "trois impacts": "touchée", "jambe puis torse": "touchée",
	"à côté": "manquée", "trop tôt": "anticipé", "annoncé en retard": "touchée", "tir de trop": "touchée", "à tort": "erreur", "rien": "correct",
	"passant touché": "erreur"}
var game: Stand3D
var mode := "decision"
var step := {}
var seen := {"menace": 0, "autre": 0}
var expected: Array = []
var fails := 0
var capture := ""

func check(ok: bool, what: String) -> void:
	print(("ok      " if ok else "ECHEC   ") + what)
	fails += int(not ok)

func _ready() -> void:
	set_anchors_preset(PRESET_FULL_RECT)
	for a in OS.get_cmdline_user_args():
		if a in ["decision", "assaut"]:
			mode = a
		elif a in Decor.PLACES:
			Session.place = a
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

func _process(_d: float) -> void:
	if game == null:
		return
	var t := Tracker.now()
	if game.cur.is_empty():
		step = {}
		game.next_at = minf(game.next_at, t + 0.1)
		return
	var plans: Array = DECISION if mode == "decision" else ASSAUT
	if step.is_empty():
		var kind: String = "menace" if game.cur.threat else "autre"
		step = {"n": 0, "at": 0.4, "plan": plans[seen.menace] if kind == "menace" else ("à tort" if seen.autre == 0 else "rien")}
		seen[kind] += 1
		expected.append(step.plan)
		game.person.resist = {"deux impacts": 2, "trois impacts": 3}.get(step.plan, 1)
		if mode == "decision":
			game.person.act_at = t + 0.3
		else:
			game._wait = 0.0
	var c: Dictionary = game.cur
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

func _next(wait: float) -> void:
	step.n += 1
	step.at += wait

func _done(screen: String, _args: Dictionary) -> void:
	var rounds: Array = Session.last.rounds
	check(screen == "debrief" and rounds.size() == game.count, "séance de %d manches enregistrée" % game.count)
	for i in expected.size():
		var r: Dictionary = rounds[i]
		var plan: String = expected[i]
		check(r.outcome == WANT[plan], "%s (%s%s, %s m) : %s, zone %s, 1er impact %s, arrêt %s" % [plan, r.item, ", hésite" if r.hesitation else "",
			r.distance_m, r.outcome, r.zone, r.reaction_s, r.stop_s])
		if r.has("bystanders") and r.bystanders != int(plan == "passant touché"):
			check(false, "  %d passant(s) touché(s)" % r.bystanders)
		if plan in ["torse", "tête"]:
			check(r.reaction_s != null and absf(r.reaction_s - 0.4) < 0.12 and r.stop_s == r.reaction_s, "  réaction mesurée depuis l'arme visible")
		if plan in ["deux impacts", "trois impacts"]:
			check(r.stop_s != null and r.stop_s > r.reaction_s + 0.25 and r.needed == r.shots, "  arrêté seulement au dernier impact")
		if plan == "tir de trop":
			check(r.shot_list[-1].extra and not r.shot_list[0].extra, "  tir après l'arrêt compté comme de trop")
	if game._crowd:
		check("passant touché" in expected, "tir perdu sur un passant essayé")
	if mode == "assaut":
		var d := []
		for r in rounds:
			d.append(r.distance_m)
		check(d.min() < 10.0, "la distance s'adapte : %s" % [d])
	get_tree().quit(int(fails > 0))
