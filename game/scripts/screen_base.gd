class_name ScreenBase
extends Control
## Outils de dessin communs aux écrans.

signal goto(screen: String, args: Dictionary)

const BG := Color("14181d")
const INK := Color("e9edf2")
const MUTED := Color("8c97a5")
const ACCENT := Color("ffb020")
const GOOD := Color("4cc38a")
const BAD := Color("ff5d5d")

func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE

func _process(_d: float) -> void:
	queue_redraw()

func text(s: String, pos: Vector2, font_size := 28, color := INK, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	draw_string(ThemeDB.fallback_font, pos, s, align, width, font_size, color)

func centered(s: String, y: float, font_size := 40, color := INK) -> void:
	text(s, Vector2(0, y), font_size, color, HORIZONTAL_ALIGNMENT_CENTER, size.x)

## Nombre écrit avec une virgule.
static func num(x: float, digits := 2) -> String:
	return ("%.*f" % [digits, x]).replace(".", ",")

func to_px(p: Vector2) -> Vector2:
	return p * size

func draw_trace(trace: Array, map: Callable) -> void:
	# Bleu : approche. Orange : dernières 250 ms avant le tir. Rouge : après.
	for i in range(1, trace.size()):
		var dt: float = trace[i][0]
		var c := Color("4aa3ff") if dt < -0.25 else (ACCENT if dt <= 0.0 else BAD)
		draw_line(map.call(Vector2(trace[i - 1][1], trace[i - 1][2])), map.call(Vector2(trace[i][1], trace[i][2])), c, 2.0, true)

## Habille un bouton : fond uni, bord orange s'il est choisi, liseré clair si Entrée le déclenche.
static func dress(b: Button, side := 12) -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var s := StyleBoxFlat.new()
		s.bg_color = Color("2a333d") if state in ["hover", "pressed", "hover_pressed"] else Color("1e252d")
		s.set_corner_radius_all(10)
		s.set_content_margin_all(12)
		s.content_margin_left = side
		s.content_margin_right = side
		if state == "focus":
			s.draw_center = false
			s.set_border_width_all(3)
			s.border_color = INK
			s.set_expand_margin_all(6)
		elif b.toggle_mode and "pressed" in state:
			s.set_border_width_all(5)
			s.border_color = ACCENT
		b.add_theme_stylebox_override(state, s)

func tracking_banner() -> void:
	if Tracker.connected and not Tracker.valid:
		centered("Arme non suivie", size.y - 30, 26, BAD)
