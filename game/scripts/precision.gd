extends ScreenBase
## Dix tirs sur une cible de 50 cm, affichée à sa taille apparente pour la distance simulée.

const SHOTS := 10
const RADIUS_CM := 25.0          # rayon de la cible réelle
const RANGES := [5.0, 7.0, 10.0, 15.0, 25.0]
var range_m := 5.0
var hits: Array = []             # {cm: Vector2, score, trace}
var flash := -10.0
var missed := 0

func _ready() -> void:
	range_m = get_meta("args", {}).get("range_m", range_m)      # « Recommencer » garde la distance
	Tracker.shot.connect(_on_shot)

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and hits.is_empty() and e.keycode in [KEY_LEFT, KEY_RIGHT]:
		var i: int = RANGES.find(range_m) + (1 if e.keycode == KEY_RIGHT else -1)
		range_m = RANGES[clampi(i, 0, RANGES.size() - 1)]

## cm sur la cible réelle -> pixels
func scale_px() -> Vector2:
	return Session.px_per_cm(size) * (Session.distance_cm / 100.0 / range_m)

func to_cm(p: Vector2) -> Vector2:
	return (to_px(p) - size / 2) / scale_px()

func from_cm(c: Vector2) -> Vector2:
	return size / 2 + c * scale_px()

func _on_shot(s: Dictionary) -> void:
	if not s.valid:
		missed += 1
		return
	if hits.size() >= SHOTS:
		return
	var cm := to_cm(s.pos)
	var tr := []
	for p in s.trace:
		var q := to_cm(Vector2(p[1], p[2]))
		tr.append([p[0], q.x, q.y])
	hits.append({"cm": cm, "score": Stats.score_of(cm), "trace": tr})
	flash = Tracker.now()
	if hits.size() == SHOTS:
		var r := {"mode": "precision", "range_m": range_m, "shots": []}
		for h in hits:
			r.shots.append({"x_cm": h.cm.x, "y_cm": h.cm.y, "score": h.score, "trace": h.trace})
		Session.store(r)
		get_tree().create_timer(1.2).timeout.connect(func(): goto.emit("debrief", {}))

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("59636b"))
	draw_rect(Rect2(0, size.y * .72, size.x, size.y * .28), Color("474e54"))
	draw_target(size / 2, scale_px())
	for i in hits.size():
		draw_circle(from_cm(hits[i].cm), 7, BAD if i == hits.size() - 1 else Color("c9d1da"))
		draw_arc(from_cm(hits[i].cm), 7, 0, TAU, 24, Color.BLACK, 1.5, true)
	if hits.size() and Tracker.now() - flash < 1.2:
		var last: Dictionary = hits[-1]
		text(str(last.score), from_cm(last.cm) + Vector2(16, -12), 40, ACCENT)
	var sum := 0
	for h in hits:
		sum += h.score
	text("%d m" % int(range_m), Vector2(50, 70), 44)
	text("Tir %d / %d" % [hits.size(), SHOTS], Vector2(50, 118), 30)
	text("%d points" % sum, Vector2(50, 160), 30)
	if hits.is_empty():
		centered("Flèches gauche et droite : distance. Tirez quand vous êtes prêt", size.y - 80, 28)
	tracking_banner()

func draw_target(c: Vector2, k: Vector2) -> void:
	draw_set_transform(c, 0, k)
	draw_rect(Rect2(-27, -27, 54, 54), Color("efe9da"))
	for ring in range(1, 11):
		var r := (11 - ring) * 2.5
		draw_circle(Vector2.ZERO, r, Color("1b1b1b") if ring >= 7 else Color("efe9da"))
		draw_arc(Vector2.ZERO, r, 0, TAU, 96, Color("efe9da") if ring >= 7 else Color("1b1b1b"), 0.12, true)
	draw_set_transform(Vector2.ZERO)
