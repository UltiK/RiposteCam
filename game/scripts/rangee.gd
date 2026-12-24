class_name Rangee
extends Button
## Une ligne des listes du menu. Survolée ou choisie au clavier, elle s'avance et s'éclaire.

const INK := ScreenBase.INK
var head := ""
var sub := ""
var symbol := ""           # voir _symbol ; vide : aucun
var tall := false          # les trois grandes lignes de l'accueil
var mark := 0              # pastille : 1 tout va bien, -1 quelque chose manque
var _glow := 0.0

func _init(title := "", note := "", icon_name := "") -> void:
	head = title
	sub = note
	symbol = icon_name
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())
	mouse_entered.connect(grab_focus)

func _process(d: float) -> void:
	var to := 1.0 if has_focus() or button_pressed else 0.0
	if _glow != to:
		_glow = move_toward(_glow, to, d * 7)
		queue_redraw()

func _draw() -> void:
	var g := smoothstep(0.0, 1.0, _glow)
	var lit := g * (1.0 if has_focus() or not toggle_mode else .75)
	var r := Rect2(Vector2(14 * g if not toggle_mode else 0.0, 0), size)
	Plaque.of({"top": Color("232b35", .78).lerp(Color("3d4754", .95), lit), "bottom": Color("151a21", .80).lerp(Color("222a34", .95), lit),
		"light": Color(1, 1, 1, .12).lerp(Color(ScreenBase.ACCENT, .85), lit), "dark": Color(1, 1, 1, .03).lerp(Color(ScreenBase.ACCENT, .18), lit),
		"radius": 20.0 if tall else 14.0, "halo": 22 if tall else 12, "drop": 8.0 if tall else 4.0}).draw(get_canvas_item(), r)
	# barre orange à gauche
	var h := size.y * lerpf(.0, .56, lit)
	if h > 1.0:
		Plaque.of({"top": Color("ffc857"), "bottom": Color("ff9500"), "edge": 0.0, "radius": 3.0, "halo": 10, "drop": 0.0, "shade": Color(ScreenBase.ACCENT, .35)}) \
			.draw(get_canvas_item(), Rect2(r.position.x + (14 if tall else 10), (size.y - h) / 2, 6, h))
	var x := r.position.x + (44.0 if tall else 32.0)
	if symbol:
		var c := Vector2(x + (34 if tall else 18), size.y / 2)
		_symbol(c, 30.0 if tall else 17.0, INK.lerp(ScreenBase.ACCENT, lit))
		x += 104 if tall else 56
	var big := 46 if tall else 30
	var small := 25 if tall else 21
	var bold: Font = ScreenBase.heavy()
	var font := ThemeDB.fallback_font
	var block := big * .74 + (small * 1.3 if sub else 0.0)
	var y := (size.y - block) / 2 + big * .74
	draw_string(bold, Vector2(x, y), head, HORIZONTAL_ALIGNMENT_LEFT, -1, big, INK)
	if sub:
		draw_string(font, Vector2(x, y + small * 1.3), sub, HORIZONTAL_ALIGNMENT_LEFT, r.end.x - x - 60, small, ScreenBase.MUTED.lerp(Color("c3ccd8"), lit))
	var e := Vector2(r.end.x - (44 if tall else 28), size.y / 2)
	if mark:
		var c := ScreenBase.GOOD if mark > 0 else ScreenBase.BAD
		draw_circle(e - Vector2(46, 0), 15, Color(c, .18), true, -1, true)
		draw_circle(e - Vector2(46, 0), 8, c, true, -1, true)
	if not toggle_mode and symbol != "retour":
		var k := 11.0 if tall else 7.0
		draw_polyline([e + Vector2(-k / 2, -k), e + Vector2(k / 2, 0), e + Vector2(-k / 2, k)], ScreenBase.MUTED.lerp(ScreenBase.ACCENT, lit), 3.5 if tall else 2.5, true)

## Pictogramme tracé au trait, de rayon r.
func _symbol(c: Vector2, r: float, ink: Color) -> void:
	var w := r * .13
	var line := func(a: Vector2, b: Vector2): draw_line(c + a * r, c + b * r, ink, w, true)
	var box := func(a: Vector2, b: Vector2):
		var p := [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y), a, Vector2(b.x, a.y)]
		draw_polyline(p.map(func(q): return c + q * r), ink, w, true)
	match symbol:
		"cible":
			draw_arc(c, r * .72, 0, TAU, 48, ink, w, true)
			draw_circle(c, r * .16, ink, true, -1, true)
			for a in 4:
				var u := Vector2.from_angle(a * PI / 2)
				line.call(u * .46, u)
		"calibrage":
			for q in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				draw_polyline([c + q * r * .86 * Vector2(.45, 1), c + q * r * .86, c + q * r * .86 * Vector2(1, .45)], ink, w, true)
			draw_arc(c, r * .34, 0, TAU, 32, ink, w, true)
			draw_circle(c, r * .1, ink, true, -1, true)
		"reglages":
			for l in [[-.62, .35], [0.0, -.4], [.62, .1]]:
				line.call(Vector2(-.9, l[0]), Vector2(l[1] - .2, l[0]))
				line.call(Vector2(l[1] + .2, l[0]), Vector2(.9, l[0]))
				draw_arc(c + Vector2(l[1], l[0]) * r, r * .2, 0, TAU, 24, ink, w, true)
		"camera":
			box.call(Vector2(-.95, -.5), Vector2(.4, .5))
			draw_polyline([c + Vector2(.4, -.12) * r, c + Vector2(.95, -.45) * r, c + Vector2(.95, .45) * r, c + Vector2(.4, .12) * r], ink, w, true)
		"ecran":
			box.call(Vector2(-.95, -.7), Vector2(.95, .4))
			line.call(Vector2(0, .4), Vector2(0, .75))
			line.call(Vector2(-.4, .78), Vector2(.4, .78))
		"suivi":
			for k in 3:
				draw_arc(c + Vector2(-.6, .6) * r, r * (.45 + .42 * k), -PI / 2, 0, 24, ink, w, true)
			draw_circle(c + Vector2(-.6, .6) * r, r * .14, ink, true, -1, true)
		"son":
			draw_polyline([Vector2(-.9, -.28), Vector2(-.5, -.28), Vector2(0, -.7), Vector2(0, .7), Vector2(-.5, .28), Vector2(-.9, .28), Vector2(-.9, -.28)].map(func(q): return c + q * r), ink, w, true)
			for k in 2:
				draw_arc(c + Vector2(.1, 0) * r, r * (.4 + .36 * k), -.8, .8, 20, ink, w, true)
		"exercices":
			for k in 3:
				var y := -.6 + .6 * k
				draw_circle(c + Vector2(-.75, y) * r, r * .13, ink, true, -1, true)
				line.call(Vector2(-.35, y), Vector2(.9, y))
		"retour":
			draw_polyline([c + Vector2(.3, -.6) * r, c + Vector2(-.3, 0) * r, c + Vector2(.3, .6) * r], ink, w * 1.4, true)
