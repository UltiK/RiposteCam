extends ScreenBase
## Vue de test : uniquement le point visé par le canon, sa trace et le journal des actions.

var trail: Array = []
var shots: Array = []
var journal: Array = []
var was_valid := true
var was_source := ""
const BONES := [["epaule_g", "epaule_d"], ["epaule_g", "coude_g"], ["coude_g", "poignet_g"], ["epaule_d", "coude_d"], ["coude_d", "poignet_d"],
	["epaule_g", "hanche_g"], ["epaule_d", "hanche_d"], ["hanche_g", "hanche_d"], ["hanche_g", "genou_g"], ["hanche_d", "genou_d"], ["genou_g", "cheville_g"], ["genou_d", "cheville_d"]]

func _ready() -> void:
	Tracker.shot.connect(func(s):
		if s.valid:
			shots.append(s)
			_log("TIR  x %s %%  y %s %%" % [num(s.pos.x * 100, 1), num(s.pos.y * 100, 1)], BAD)
		else:
			_log("TIR entendu, arme non vue", ACCENT))
	Tracker.message.connect(func(m):
		if m.get("type") == "noise":
			_log("Bruit écarté : %s (%+d dB par rapport à vos tirs)" % [m.why, m.gap], MUTED)
		elif m.get("type") == "reload":
			_log("Changement de chargeur reconnu", GOOD)
		elif m.get("type") == "aim" and m.valid and m.source != was_source:
			was_source = m.source
			_log("Suivi par %s" % m.source, INK))

func _log(s: String, c: Color) -> void:
	journal.push_front([Time.get_time_string_from_system(), s, c])
	if journal.size() > 14:
		journal.pop_back()

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and e.keycode == KEY_SPACE:
		shots.clear()

func _process(d: float) -> void:
	super(d)
	var t := Tracker.now()
	if Tracker.valid:
		trail.append([t, Tracker.aim])
	while trail.size() and t - trail[0][0] > 1.5:
		trail.pop_front()
	if Tracker.valid != was_valid:
		was_valid = Tracker.valid
		_log("Arme retrouvée" if was_valid else "Arme perdue", GOOD if was_valid else BAD)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	for i in range(1, 10):
		var c := Color(1, 1, 1, .16 if i == 5 else .05)
		draw_line(Vector2(size.x * i / 10, 0), Vector2(size.x * i / 10, size.y), c, 1)
		draw_line(Vector2(0, size.y * i / 10), Vector2(size.x, size.y * i / 10), c, 1)
	for i in range(1, trail.size()):
		var a: float = 1.0 - (Tracker.now() - trail[i][0]) / 1.5
		if trail[i][0] - trail[i - 1][0] < .1:
			draw_line(to_px(trail[i - 1][1]), to_px(trail[i][1]), Color(GOOD, clampf(a, 0, 1)), 3, true)
	for i in shots.size():
		var p := to_px(shots[i].pos)
		draw_arc(p, 14, 0, TAU, 32, BAD, 3, true)
		text(str(i + 1), p + Vector2(18, 8), 22, BAD)
	if shots.size():
		draw_trace(shots[-1].trace, to_px)
	if Tracker.valid:
		var p := to_px(Tracker.aim)
		draw_circle(p, 9, GOOD)
		draw_arc(p, 24, 0, TAU, 48, GOOD, 2, true)
	else:
		centered("Arme non suivie", size.y * .5, 48, BAD)
	var y := 60.0
	for e in journal:
		text(e[0] + "  " + e[1], Vector2(40, y), 22, e[2])
		y += 30
	var st: Dictionary = Tracker.status
	var info := "Souris (suivi non lancé)" if not Tracker.connected else "%d images/s   calcul %s ms" % [st.get("fps", 0), num(st.get("compute_ms", 0.0), 1)] \
		+ ("   coupures du son %d" % st.sound_lost if st.get("sound_lost", 0) else "")
	text(info, Vector2(40, size.y - 40), 24, MUTED)
	text("Espace : effacer", Vector2(size.x - 260, size.y - 40), 24, MUTED)
	_skeleton(st.get("body", {}), Rect2(size.x - 380, 40, 340, 191))

func _skeleton(b: Dictionary, r: Rect2) -> void:
	if b.is_empty():
		return
	draw_rect(r, Color(1, 1, 1, .06))
	# Image miroir : la droite du tireur est à droite.
	var at := func(n): return r.position + Vector2(1.0 - b[n][0], b[n][1]) * r.size
	for k in BONES:
		if b.has(k[0]) and b.has(k[1]) and b[k[0]][2] > .4 and b[k[1]][2] > .4:
			draw_line(at.call(k[0]), at.call(k[1]), Color("4aa3ff"), 3, true)
