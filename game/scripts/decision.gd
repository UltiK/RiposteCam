extends ScreenBase
## Décision en 3D : une personne à la fois. Tirer seulement si elle présente une arme.
## Le temps de réaction part de l'instant où l'arme sort de derrière le corps, pas de l'apparition de la personne.
## La salle est vue à l'échelle réelle depuis la position du tireur (largeur d'écran et distance du menu).

const COUNT := 12
const EYE := Vector3(0, 1.6, 0)
const PEOPLE := ["male_adult_01", "male_adult_05", "male_adult_08", "male_adult_14", "male_adult_18",
	"female_adult_01", "female_adult_05", "female_adult_11"]
const LATE := 0.2          # s, un tir est connu avec un léger retard : on attend avant de conclure
const FADE := 0.14

var rng := RandomNumberGenerator.new()
var rounds: Array = []
var person: Personnage
var cur := {}
var next_at := 0.0
var feedback := {"t": -10.0, "text": "", "ok": true, "pos": Vector2.ZERO}
var _cast := {}
var _order: Array = []
var _deck: Array = []
var _cam := Camera3D.new()
var _decor := Decor.new()
var _flash := OmniLight3D.new()
var _flash_at := -10.0
var _near := 5.0           # distance à laquelle une personne tient juste dans l'image
var _tan := 0.3
var _checked := -10.0

func _ready() -> void:
	rng.randomize()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--graine="):
			rng.seed = int(a.get_slice("=", 1))
	var fov := clampf(rad_to_deg(2.0 * atan(Session.screen_h_cm() / 2.0 / Session.distance_cm)), 5.0, 60.0)
	_tan = tan(deg_to_rad(fov / 2.0))
	_near = maxf(2.15 / (2.0 * _tan), 3.0)
	_decor.build(_near * 1.45 + 3.5, (_near * 1.45 + 3.5) * _tan * _aspect())
	add_child(_decor)
	_cam.fov = fov
	_cam.far = 200.0
	_cam.position = EYE
	_cam.rotation.x = -atan((EYE.y - 1.0) / (_near * 1.15))
	add_child(_cam)
	_cam.make_current()
	_flash.light_color = Color("ffd9a0")
	_flash.omni_range = 6.0
	_flash.visible = false
	add_child(_flash)
	for id in PEOPLE:
		var p := Personnage.new()
		add_child(p)
		p.setup(id)
		p.visible = false
		p.process_mode = PROCESS_MODE_DISABLED
		_cast[id] = p
	_build_deck()
	next_at = Tracker.now() + 2.5
	Tracker.shot.connect(_on_shot)

func _aspect() -> float:
	var s := DisplayServer.window_get_size()
	return float(s.x) / maxf(s.y, 1.0)

## Moitié de menaces, un tiers d'hésitations, dans un ordre imprévisible.
func _build_deck() -> void:
	var items := []
	for i in COUNT:
		items.append("arme" if i < COUNT / 2 else ("telephone" if i % 2 == 0 else "mains"))
	for i in COUNT:
		_deck.append({"item": items[i], "hesitates": rng.randf() < 0.35})
	for i in range(COUNT - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var x = _deck[i]
		_deck[i] = _deck[j]
		_deck[j] = x

func _spawn(t: float) -> void:
	if _order.is_empty():
		_order = PEOPLE.duplicate()
		for i in range(_order.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var x = _order[i]
			_order[i] = _order[j]
			_order[j] = x
	person = _cast[_order.pop_back()]
	var d: Dictionary = _deck[rounds.size()]
	var dist := _near * rng.randf_range(1.0, 1.45)
	person.position = Vector3(rng.randf_range(-.55, .55) * dist * _tan * _aspect(), 0, -dist)
	person.rotation.y = atan2(-person.position.x, dist)
	person.process_mode = PROCESS_MODE_INHERIT
	person.visible = true
	person.begin(d.item, d.hesitates, rng)
	person.act_at = t + rng.randf_range(1.2, 3.8)
	cur = {"item": d.item, "hesitates": d.hesitates, "threat": d.item == "arme", "dist": dist, "start": t, "seen": -1.0,
		"fires_in": rng.randf_range(1.5, 2.2), "enemy_at": -1.0, "outcome": "", "end": INF, "shots": [], "zone": null, "reaction": null}

func _process(delta: float) -> void:
	super(delta)
	var t := Tracker.now()
	_flash.visible = t - _flash_at < 0.05
	if cur.is_empty():
		if t >= next_at and rounds.size() < COUNT:
			_spawn(t)
		return
	if cur.outcome == "":
		_advance(t)
	if t > cur.end:
		_close()

func _advance(t: float) -> void:
	if cur.threat:
		# Test exact mais coûteux : au plus toutes les 15 ms, et seulement pendant que l'arme sort.
		if cur.seen < 0 and t - _checked > 0.015:
			_checked = t
			if person.exposed(EYE):
				cur.seen = t
		if cur.seen > 0 and cur.enemy_at < 0 and t - cur.seen > cur.fires_in:
			cur.enemy_at = t
			_flash_at = t
			_flash.position = person.muzzle()
			Sons.enemy_shot()
		# Votre tir a pu partir juste avant le sien : on laisse le temps au suivi de l'annoncer.
		if cur.enemy_at > 0 and t - cur.enemy_at > LATE:
			_conclude("manquée", t, 1.0)
			_say("Il a tiré le premier", false, Vector2(.5, .2))
	elif t > person.act_at + person.pause + (0.6 if cur.item == "mains" else 0.45) + 2.4:
		_conclude("correct", t, 0.0)

func _conclude(outcome: String, t: float, hold: float) -> void:
	cur.outcome = outcome
	cur.end = t + hold

func _close() -> void:
	rounds.append({"threat": cur.threat, "item": cur.item, "hesitation": cur.hesitates, "outcome": cur.outcome, "zone": cur.zone,
		"reaction_s": cur.reaction, "shots": cur.shots.size(), "shot_list": cur.shots, "distance_m": snappedf(cur.dist, .1)})
	person.visible = false
	person.process_mode = PROCESS_MODE_DISABLED
	cur = {}
	next_at = Tracker.now() + rng.randf_range(0.5, 1.2)
	if rounds.size() == COUNT:
		Session.store({"mode": "decision", "version": 2, "rounds": rounds})
		get_tree().create_timer(1.0).timeout.connect(func(): goto.emit("debrief", {}))

func _say(s: String, ok: bool, pos: Vector2) -> void:
	feedback = {"t": Tracker.now(), "text": s, "ok": ok, "pos": pos}

## Direction monde d'un point de l'écran (0..1), quelle que soit la forme de la fenêtre.
func ray(p: Vector2) -> Vector3:
	return (_cam.basis * Vector3((p.x * 2 - 1) * _tan * _aspect(), (1 - p.y * 2) * _tan, -1)).normalized()

func _on_shot(s: Dictionary) -> void:
	Sons.shot()
	if not s.valid:
		return
	var dir := ray(s.pos)
	var h := person.hit(EYE, dir, s.time) if not cur.is_empty() and s.time >= cur.start else {}
	if h.is_empty():
		_decor.impact(EYE, dir)
	else:
		person.mark(h)
		_decor.puff(h.world, -dir, Color("8d8782"))
	if cur.is_empty() or s.time < cur.start:
		return
	var from_threat = s.time - cur.seen if cur.seen > 0 else null
	cur.shots.append({"zone": h.get("zone", "à côté"), "after_threat_s": from_threat})
	if cur.outcome != "":
		return
	if h.is_empty():
		_say("À côté", false, s.pos)
		return
	var stops: bool = h.zone in Personnage.EFFECTIVE
	cur.zone = h.zone if cur.zone == null or stops else cur.zone
	var t := Tracker.now()
	if not cur.threat:
		_say("Non hostile !", false, s.pos)
		cur.reaction = null
		person.fall(t)
		_conclude("erreur", t, 1.8)
	elif cur.seen < 0 or s.time < cur.seen:
		_say("Tir avant que l'arme soit visible", false, s.pos)
		person.fall(t)
		_conclude("anticipé", t, 1.8)
	elif cur.enemy_at > 0 and s.time > cur.enemy_at:
		return
	elif not stops:
		_say("%s : toujours menaçant" % h.zone.capitalize(), false, s.pos)
	else:
		cur.reaction = from_threat
		_say("%s   %.2f s" % [h.zone.capitalize(), from_threat], true, s.pos)
		person.fall(t)
		_conclude("touchée", t, 1.8)

func _draw() -> void:
	var t := Tracker.now()
	var dark := 0.0
	if cur.is_empty():
		dark = 1.0 if not rounds.is_empty() else 0.0
	else:
		dark = maxf(1.0 - (t - cur.start) / FADE if not rounds.is_empty() else 0.0, 1.0 - (cur.end - t) / FADE)
	if dark > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.025, 0.03, clampf(dark, 0.0, 1.0)))
	if not cur.is_empty() and cur.enemy_at > 0 and cur.outcome != "touchée":
		var a := clampf(1.0 - (t - cur.enemy_at) / 0.8, 0.0, 1.0)
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.75, 0.05, 0.05, 0.4 * a))
	if t - feedback.t < 1.6:
		var p := to_px(feedback.pos) + Vector2(24, -24)
		var w := ThemeDB.fallback_font.get_string_size(feedback.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 38).x
		p = Vector2(clampf(p.x, 30, size.x - w - 30), clampf(p.y, 60, size.y - 60))
		draw_rect(Rect2(p + Vector2(-14, -40), Vector2(w + 28, 54)), Color(0, 0, 0, .55))
		text(feedback.text, p, 38, GOOD if feedback.ok else BAD)
	text("%d / %d" % [mini(rounds.size() + int(not cur.is_empty()), COUNT), COUNT], Vector2(50, 70), 34, Color(1, 1, 1, .7))
	if rounds.is_empty() and cur.is_empty():
		draw_rect(Rect2(0, size.y * .12 - 62, size.x, 90), Color(0, 0, 0, .55))
		centered("Tirez uniquement si la personne présente une arme", size.y * .12, 40)
	tracking_banner()
