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

var _pictures := {}
static var _behind: GradientTexture2D
static var _heavy: Font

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

## Habille un bouton : relief, bord orange s'il est choisi, liseré clair si Entrée le déclenche. main : l'action principale, tout en orange.
static func dress(b: Button, side := 12, main := false) -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var lit: bool = state in ["hover", "pressed", "hover_pressed"]
		var look := {"top": Color("384352") if lit else Color("2a333e"), "bottom": Color("262f3a") if lit else Color("1b222a"), "halo": 12}
		if state == "disabled":
			look.merge({"top": Color("20272f", .7), "bottom": Color("181d23", .7), "halo": 0}, true)
		elif state == "focus":
			look = {"top": Color(0, 0, 0, 0), "bottom": Color(0, 0, 0, 0), "light": INK, "dark": INK, "edge": 3.0, "radius": 19.0, "halo": 0}
		elif main:
			look.merge({"top": Color("ffd06b") if lit else Color("ffc34d"), "bottom": Color("ffa21a") if lit else Color("f79400"), "light": Color(1, 1, 1, .7),
				"dark": Color(1, .6, 0, .4), "shade": Color(ACCENT, .28), "halo": 24}, true)
		elif b.toggle_mode and "pressed" in state:
			look.merge({"top": Color("4a3f2a"), "bottom": Color("2c2820"), "light": ACCENT, "dark": Color("ff9500"), "edge": 3.5, "shade": Color(ACCENT, .22), "halo": 18, "drop": 0.0}, true)
		var s := Plaque.of(look, side, 12)
		if state == "focus":
			s.spread = 6.0
		b.add_theme_stylebox_override(state, s)
	if main:
		for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
			b.add_theme_color_override(state, Color("1d1503"))
		b.add_theme_font_override("font", heavy())

## Police des titres.
static func heavy() -> Font:
	if _heavy == null:
		_heavy = load("res://assets/polices/barlow-600.woff2")
	return _heavy

func title(s: String, pos: Vector2, font_size := 60, color := INK) -> void:
	draw_string(heavy(), pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)

## Fond des écrans : gris bleu éclairé d'en haut, avec une photo en transparence s'il y en a une.
func behind(photo := "", shown := .16) -> void:
	if _behind == null:
		_behind = GradientTexture2D.new()
		_behind.width = 256
		_behind.height = 144
		_behind.fill = GradientTexture2D.FILL_RADIAL
		_behind.fill_from = Vector2(.3, -.1)
		_behind.fill_to = Vector2(1.05, 1.0)
		_behind.gradient = Gradient.new()
		_behind.gradient.offsets = PackedFloat32Array([0, .5, 1])
		_behind.gradient.colors = PackedColorArray([Color("26303c"), Color("151a21"), Color("0c0f13")])
	draw_texture_rect(_behind, Rect2(Vector2.ZERO, size), false)
	if photo:
		draw_texture_rect(picture(photo), Rect2(Vector2.ZERO, size), false, Color(1, 1, 1, shown))

## Photo d'un exercice, gardée tant que l'écran est ouvert : le dessin ne la retient pas.
func picture(exercise_name: String) -> Texture2D:
	if not _pictures.has(exercise_name):
		_pictures[exercise_name] = load("res://assets/menu/%s.jpg" % exercise_name)
	return _pictures[exercise_name]

## Cadre où poser du texte ou des réglages.
func panel(r: Rect2) -> void:
	Plaque.of({"top": Color("222a34", .82), "bottom": Color("141920", .86), "light": Color(1, 1, 1, .14), "radius": 22.0, "halo": 28, "drop": 10.0}).draw(get_canvas_item(), r)

## Police et apparence des listes, des champs et des menus déroulants, pour toute la fenêtre.
static func theme_all() -> Theme:
	var t := Theme.new()
	ThemeDB.fallback_font = load("res://assets/polices/barlow-500.woff2")      # celle des textes dessinés
	t.default_font = ThemeDB.fallback_font
	var field := {"top": Color("1a2028"), "bottom": Color("222a34"), "light": Color(1, 1, 1, .08), "dark": Color(1, 1, 1, .18), "radius": 10.0, "halo": 0}      # creusé
	var clear := {"top": Color(0, 0, 0, 0), "bottom": Color(0, 0, 0, 0)}
	var looks := {"normal": {}, "hover": {"top": Color("26303b"), "bottom": Color("303b48")}, "disabled": {"top": Color("171c22"), "bottom": Color("171c22")},
		"focus": clear.merged({"light": ACCENT, "dark": ACCENT, "edge": 2.0})}
	looks.pressed = looks.hover
	for state in looks:
		for kind in ["OptionButton", "LineEdit"]:
			t.set_stylebox(state, kind, Plaque.of(field.merged(looks[state], true), 16, 6))
	t.set_stylebox("read_only", "LineEdit", Plaque.of(field, 16, 6))
	t.set_stylebox("panel", "PopupMenu", Plaque.of({"top": Color("2b3541"), "bottom": Color("20272f"), "halo": 0, "radius": 12.0}, 10, 10))
	t.set_stylebox("hover", "PopupMenu", Plaque.of({"top": Color("4a3f2a"), "bottom": Color("3a3222"), "light": Color(ACCENT, .5), "dark": Color(ACCENT, .3), "halo": 0, "radius": 8.0}, 10, 4))
	var arrow := func(d: String) -> Texture2D:
		var img := Image.new()
		img.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="14" height="14"><path d="%s" fill="none" stroke="#c3ccd8" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>' % d, 2.0)
		var tex := ImageTexture.create_from_image(img)
		tex.set_size_override(Vector2i(14, 14))
		return tex
	t.set_icon("arrow", "OptionButton", arrow.call("M2 5 L7 10 L12 5"))
	t.set_constant("arrow_margin", "OptionButton", 18)
	for state in ["", "_hover", "_pressed", "_disabled"]:
		t.set_icon("up" + state, "SpinBox", arrow.call("M3 9 L7 5 L11 9"))
		t.set_icon("down" + state, "SpinBox", arrow.call("M3 5 L7 9 L11 5"))
	t.set_constant("v_separation", "PopupMenu", 14)
	for c in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
		t.set_color(c, "OptionButton", INK)
		t.set_color(c, "Button", INK)
	t.set_color("font_color", "PopupMenu", INK)
	return t

func tracking_banner() -> void:
	if Tracker.connected and not Tracker.valid:
		centered("Arme non suivie", size.y - 30, 26, BAD)
