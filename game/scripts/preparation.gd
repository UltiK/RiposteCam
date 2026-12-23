extends ScreenBase
## Avant un exercice en 3D : choix du lieu. Le choix est gardé pour la fois suivante.

const TITLES := {"decision": "Décision", "assaut": "Attaque au couteau"}
const CARD := Vector2(400, 290)
var exercise := "decision"

func _ready() -> void:
	exercise = get_meta("args", {}).get("exercise", exercise)
	var group := ButtonGroup.new()
	var row := HBoxContainer.new()
	row.position = Vector2(120, 290)
	row.add_theme_constant_override("separation", 26)
	add_child(row)
	for p in Decor.PLACES:
		var b := _card(Decor.PLACES[p], group, Session.place == p)
		b.icon = load("res://assets/decors/%s/vignette.jpg" % p)
		b.toggled.connect(func(on): if on: Session.place = p; Session.save_settings())
		row.add_child(b)
	var start := Button.new()
	start.text = "Commencer"
	start.position = Vector2(120, 900)
	start.custom_minimum_size = Vector2(520, 96)
	start.add_theme_font_size_override("font_size", 40)
	start.pressed.connect(func(): goto.emit(exercise, {}))
	add_child(start)
	start.grab_focus()

## Bouton à garder enfoncé, avec une image au-dessus du texte ; un seul choisi par groupe.
func _card(title: String, group: ButtonGroup, chosen: bool) -> Button:
	var b := Button.new()
	b.text = title
	b.toggle_mode = true
	b.button_group = group
	b.button_pressed = chosen
	b.custom_minimum_size = CARD
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.add_theme_font_size_override("font_size", 28)
	b.add_theme_constant_override("icon_max_width", int(CARD.x) - 24)
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var s := StyleBoxFlat.new()
		s.bg_color = Color("1e252d") if state in ["normal", "focus"] else Color("2a333d")
		s.set_corner_radius_all(10)
		s.set_content_margin_all(12)
		if state == "focus":
			s.draw_center = false
		if "pressed" in state:
			s.set_border_width_all(5)
			s.border_color = ACCENT
		b.add_theme_stylebox_override(state, s)
	return b

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	text(TITLES[exercise], Vector2(120, 150), 64)
	text("Lieu", Vector2(120, 250), 34, MUTED)
	text("L : laser     T : lampe torche, dans les lieux sombres     Échap : menu", Vector2(120, size.y - 40), 24, MUTED)
