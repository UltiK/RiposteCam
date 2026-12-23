class_name Laser
extends Control
## Point laser à l'endroit visé, par-dessus les exercices. Touche L pour l'allumer ou l'éteindre.

const RED := Color("ff2a1f")
var active := false        # vrai seulement pendant un exercice
var _said_at := -10.0

func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	z_index = 100

func start(on_exercise: bool) -> void:
	active = on_exercise
	Session.laser_used = active and Session.laser
	_said_at = -10.0

func toggle() -> void:
	Session.laser = not Session.laser
	Session.laser_used = Session.laser_used or Session.laser
	Session.save_settings()
	_said_at = Tracker.now()

func lit() -> bool:
	return active and Session.laser and Tracker.valid and Rect2(0, 0, 1, 1).has_point(Tracker.aim)

func _process(_d: float) -> void:
	queue_redraw()

func _draw() -> void:
	if not active:
		return
	if Tracker.now() - _said_at < 1.2:
		draw_string(ThemeDB.fallback_font, Vector2(0, size.y - 140), "Laser allumé" if Session.laser else "Laser éteint",
			HORIZONTAL_ALIGNMENT_CENTER, size.x, 30, Color(1, 1, 1, .85))
	if lit():
		var p := Tracker.aim * size
		for halo in [[20.0, .10], [13.0, .20], [8.0, .45]]:
			draw_circle(p, halo[0], Color(RED, halo[1]), true, -1.0, true)
		draw_circle(p, 5.0, RED, true, -1.0, true)
		draw_circle(p, 2.2, Color("ffd9d2"), true, -1.0, true)
