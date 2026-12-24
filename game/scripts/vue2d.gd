extends ScreenBase
## Débogage du suivi. Tout l'écran : le point visé par le canon, sa trace et les tirs. À droite : ce que voit la caméra, les mesures de
## l'arme et du tireur, droit ou penché. À gauche : le journal.

var trail: Array = []
var shots: Array = []
var journal: Array = []
var was_valid := true
var was_source := ""
const PANEL := 720.0
const VIEW := 345.0
var lean := Penche.new()

func _ready() -> void:
	tree_exiting.connect(lean.done)
	lean.follows = Penche.PLACE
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
		lean.rest()
		Tracker.send({"cmd": "motion"})

func _process(d: float) -> void:
	super(d)
	Tracker.watch()
	lean.step(d)
	var t := Tracker.now()
	if Tracker.valid:
		trail.append([t, Tracker.aim])
	while trail.size() and t - trail[0][0] > 1.5:
		trail.pop_front()
	if Tracker.valid != was_valid:
		was_valid = Tracker.valid
		_log("Arme retrouvée" if was_valid else "Arme perdue", GOOD if was_valid else BAD)

func _draw() -> void:
	behind()
	for i in range(1, 10):
		var c := Color(1, 1, 1, .16 if i == 5 else .05)
		draw_line(Vector2(size.x * i / 10, 0), Vector2(size.x * i / 10, size.y), c, 1)
		draw_line(Vector2(0, size.y * i / 10), Vector2(size.x, size.y * i / 10), c, 1)
	var y := 60.0
	for e in journal:
		text(e[0] + "  " + e[1], Vector2(40, y), 22, e[2])
		y += 30
	var st: Dictionary = Tracker.status
	var info := "Souris (suivi non lancé)" if not Tracker.connected else "%d images/s   calcul %s ms" % [st.get("fps", 0), num(st.get("compute_ms", 0.0), 1)] \
		+ ("   coupures du son %d" % st.sound_lost if st.get("sound_lost", 0) else "")
	text(info, Vector2(40, size.y - 40), 24, MUTED)
	centered("Espace : effacer les tirs et les mesures.   Échap : menu.", size.y - 40, 24, MUTED)
	var x := size.x - PANEL - 40
	Regard.paint(self, Rect2(x, 40, PANEL, VIEW))
	y = 40 + VIEW + 40
	for part in [["Arme", Regard.weapon()], ["En mouvement", Regard.motion()], ["Tireur", Regard.player(lean)]]:
		if part[1].is_empty():
			continue
		text(part[0], Vector2(x, y), 28, ACCENT)
		y += Regard.rows(self, part[1], Vector2(x, y + 4), 24, 170) + 48
	if Tracker.connected:
		Regard.gauge(self, lean, Rect2(x, y - 22, PANEL, 14))
		text("60 cm à gauche", Vector2(x, y + 22), 20, MUTED)
		text("60 cm à droite", Vector2(x, y + 22), 20, MUTED, HORIZONTAL_ALIGNMENT_RIGHT, PANEL)
	# Par-dessus le panneau : on peut viser partout.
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
		text("Arme non suivie", Vector2(0, size.y * .55), 48, BAD, HORIZONTAL_ALIGNMENT_CENTER, x)
