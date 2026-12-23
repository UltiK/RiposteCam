extends ScreenBase
## Avant un exercice en 3D : choix du lieu et, pour l'attaque au couteau, du niveau. Les choix sont gardés pour la fois suivante.

const TITLES := {"decision": "Décision", "assaut": "Attaque au couteau"}
var exercise := "decision"

func _ready() -> void:
	exercise = get_meta("args", {}).get("exercise", exercise)
	var places := _row(290, Vector2(400, 290), Decor.PLACES, Session.place, func(p): Session.place = p)
	for p in places:
		var b: Button = places[p]
		b.text = Decor.PLACES[p]
		b.icon = load("res://assets/decors/%s/vignette.jpg" % p)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.add_theme_font_size_override("font_size", 28)
	if exercise == "assaut":
		var levels := _row(670, Vector2(542, 200), Assaut.LEVELS, Session.level, func(l): Session.level = l)
		for l in levels:
			_describe(levels[l], Assaut.LEVELS[l])
	var start := Button.new()
	start.text = "Commencer"
	start.position = Vector2(120, 900)
	start.custom_minimum_size = Vector2(520, 96)
	start.add_theme_font_size_override("font_size", 40)
	dress(start)
	start.pressed.connect(func(): goto.emit(exercise, {}))
	add_child(start)
	start.grab_focus()

## Rangée de cartes, une par clé, dont une seule reste choisie. Renvoie clé -> bouton.
func _row(y: float, card: Vector2, keys: Dictionary, chosen: String, choose: Callable) -> Dictionary:
	var row := HBoxContainer.new()
	row.position = Vector2(120, y)
	row.add_theme_constant_override("separation", 26)
	add_child(row)
	var group := ButtonGroup.new()
	var cards := {}
	for k in keys:
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = k == chosen
		b.toggled.connect(func(on): if on: choose.call(k); Session.save_settings())
		b.custom_minimum_size = card
		dress(b)
		row.add_child(b)
		cards[k] = b
	return cards

func _describe(card: Button, level: Dictionary) -> void:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(PRESET_FULL_RECT, PRESET_MODE_MINSIZE, 20)
	box.mouse_filter = MOUSE_FILTER_IGNORE
	card.add_child(box)
	var time := "%d à %d s pour réagir" % [roundi(Assaut.time_left(level, level.near)), roundi(Assaut.time_left(level, level.far))]
	for line in [[level.name, 28, INK], [time, 26, ACCENT], [level.about, 24, MUTED]]:
		var l := Label.new()
		l.text = line[0]
		l.add_theme_font_size_override("font_size", line[1])
		l.add_theme_color_override("font_color", line[2])
		box.add_child(l)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	text(TITLES[exercise], Vector2(120, 150), 64)
	text("Lieu", Vector2(120, 250), 34, MUTED)
	if exercise == "assaut":
		text("Niveau", Vector2(120, 640), 34, MUTED)
	text("L : laser     T : lampe torche, dans les lieux sombres     Échap : menu", Vector2(120, size.y - 40), 24, MUTED)
