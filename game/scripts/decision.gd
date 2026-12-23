extends ScreenBase
## Des personnages apparaissent : tirer seulement sur ceux qui tiennent une arme.

const COUNT := 12
const EXPOSURE := 1.8
const OBJECTS := ["telephone", "portefeuille", "mains_vides"]
var rng := RandomNumberGenerator.new()
var rounds: Array = []
var current := {}
var next_at := 0.0
var feedback := {"t": -10.0, "text": "", "ok": true, "pos": Vector2.ZERO}

func _ready() -> void:
	rng.randomize()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--graine="):
			rng.seed = int(a.get_slice("=", 1))
	next_at = Tracker.now() + 3.0
	Tracker.shot.connect(_on_shot)

func _spawn() -> void:
	var threat := rng.randf() < 0.55
	current = {"threat": threat, "item": "arme" if threat else OBJECTS[rng.randi() % OBJECTS.size()],
		"x": rng.randf_range(.15, .85), "h": rng.randf_range(.5, .78), "shirt": Color.from_hsv(rng.randf(), rng.randf_range(.1, .5), rng.randf_range(.3, .75)),
		"skin": [Color("e8bd9c"), Color("c99a7c"), Color("8d5b3e"), Color("4f3324")][rng.randi() % 4], "start": -1.0, "shots": 0, "hit": false}

func _process(d: float) -> void:
	super(d)
	var t := Tracker.now()
	if current.is_empty():
		if rounds.size() >= COUNT:
			return
		if t >= next_at:
			_spawn()
	elif current.start < 0:
		current.start = t   # première image affichée
	elif t - current.start > EXPOSURE + 0.15:  # marge : un tir est connu avec un léger retard
		_close("manquée" if current.threat and not current.hit else "correct")

func _close(outcome: String) -> void:
	if outcome == "manquée":
		_say("Menace non traitée", false, Vector2(current.x, .3))
	rounds.append({"threat": current.threat, "item": current.item, "outcome": outcome, "reaction_s": current.get("reaction", null), "shots": current.shots})
	current = {}
	next_at = Tracker.now() + rng.randf_range(1.0, 3.2)
	if rounds.size() == COUNT:
		Session.store({"mode": "decision", "rounds": rounds})
		get_tree().create_timer(1.5).timeout.connect(func(): goto.emit("debrief", {}))

func _say(s: String, ok: bool, pos: Vector2) -> void:
	feedback = {"t": Tracker.now(), "text": s, "ok": ok, "pos": pos}

func _on_shot(s: Dictionary) -> void:
	if current.is_empty() or current.start < 0 or s.time < current.start or not s.valid:
		return
	current.shots += 1
	var p: Vector2 = (to_px(s.pos) - Vector2(current.x * size.x, size.y * .92)) / (current.h * size.y)
	# Tronc et tête, en fraction de la taille du personnage, origine aux pieds.
	var hit := (absf(p.x) < .13 and p.y > -.84 and p.y < -.42) or p.distance_to(Vector2(0, -.92)) < .075
	if not hit:
		_say("À côté", false, s.pos)
		return
	current.reaction = s.time - current.start
	current.hit = true
	if current.threat:
		_say("%.2f s" % current.reaction, true, s.pos)
		_close("touchée")
	else:
		_say("Non hostile !", false, s.pos)
		_close("erreur")

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("7d868c"))
	draw_rect(Rect2(0, size.y * .7, size.x, size.y * .3), Color("5a6166"))
	for x in [.0, .34, .68]:
		draw_rect(Rect2(size.x * (x + .06), size.y * .2, size.x * .2, size.y * .5), Color("6c757b"))
	if not current.is_empty() and Tracker.now() - current.start <= EXPOSURE:
		_person(current)
	if Tracker.now() - feedback.t < 1.0:
		text(feedback.text, to_px(feedback.pos) + Vector2(20, -20), 40, GOOD if feedback.ok else BAD)
		if feedback.ok:
			draw_circle(to_px(feedback.pos), 8, BAD)
	text("%d / %d" % [rounds.size(), COUNT], Vector2(50, 70), 40)
	if rounds.is_empty() and current.is_empty():
		centered("Tirez uniquement sur les personnes armées", size.y * .12, 40)
	tracking_banner()

func _person(c: Dictionary) -> void:
	var h: float = c.h * size.y
	draw_set_transform(Vector2(c.x * size.x, size.y * .92), 0, Vector2(h, h))
	var dark := Color("2b3038")
	for s in [-1, 1]:
		draw_colored_polygon(PackedVector2Array([Vector2(s * .015, -.46), Vector2(s * .12, -.46), Vector2(s * .105, -.02), Vector2(s * .035, -.02)]), dark)
		draw_rect(Rect2(s * .07 - .045, -.03, .09, .03), Color("17191c"))
	draw_colored_polygon(PackedVector2Array([Vector2(-.14, -.80), Vector2(-.05, -.84), Vector2(.05, -.84), Vector2(.14, -.80), Vector2(.12, -.44), Vector2(-.12, -.44)]), c.shirt)
	draw_rect(Rect2(-.03, -.88, .06, .06), c.skin)
	draw_circle(Vector2(0, -.92), .062, c.skin)
	draw_arc(Vector2(0, -.93), .058, PI, TAU, 24, dark, .03)
	var shade: Color = c.shirt.darkened(.25)
	if c.item == "mains_vides":
		for s in [-1, 1]:
			draw_line(Vector2(s * .13, -.77), Vector2(s * .22, -.66), shade, .055)
			draw_line(Vector2(s * .22, -.66), Vector2(s * .21, -.84), shade, .045)
			draw_circle(Vector2(s * .21, -.87), .028, c.skin)
	else:
		draw_line(Vector2(-.13, -.77), Vector2(-.16, -.58), shade, .055)
		draw_line(Vector2(-.16, -.58), Vector2(-.13, -.46), shade, .045)
		draw_circle(Vector2(-.13, -.44), .026, c.skin)
		draw_line(Vector2(.13, -.77), Vector2(.17, -.62), shade, .055)
		draw_line(Vector2(.17, -.62), Vector2(.05, -.64), shade, .045)
		var ink := Color("101214")
		match c.item:
			"arme":
				draw_rect(Rect2(-.085, -.70, .11, .026), ink)
				draw_colored_polygon(PackedVector2Array([Vector2(.0, -.675), Vector2(.03, -.675), Vector2(.04, -.61), Vector2(.012, -.61)]), ink)
			"telephone":
				draw_rect(Rect2(.0, -.715, .036, .075), ink)
				draw_rect(Rect2(.004, -.708, .028, .058), Color("9fd0ff"))
			"portefeuille":
				draw_rect(Rect2(-.02, -.69, .06, .042), Color("6b4226"))
		draw_circle(Vector2(.028, -.635), .027, c.skin)
	draw_set_transform(Vector2.ZERO)
