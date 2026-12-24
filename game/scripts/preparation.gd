extends ScreenBase
## Avant un exercice en 3D : choix du lieu et, s'il y en a, du niveau. Les choix sont gardés pour la fois suivante. Survie n'a qu'un lieu :
## l'écran en donne les règles.

const TITLES := {"decision": "Décision", "assaut": "Attaque au couteau", "immersion": "Mode immersif", "survie": "Survie"}
var exercise := "decision"
var levels := {}           # niveaux de l'exercice ; vide s'il n'en a pas

func _ready() -> void:
	exercise = get_meta("args", {}).get("exercise", exercise)
	levels = {"assaut": Assaut.LEVELS, "immersion": Immersion.LEVELS}.get(exercise, {})
	if exercise == "survie":
		_explain()
	else:
		_choose()
	var start := Button.new()
	start.text = "Commencer"
	start.position = Vector2(120, 900)
	start.custom_minimum_size = Vector2(520, 96)
	start.add_theme_font_size_override("font_size", 40)
	dress(start)
	start.pressed.connect(func(): goto.emit(exercise, {}))
	add_child(start)
	start.grab_focus()

func _explain() -> void:
	var view := TextureRect.new()
	view.texture = load("res://assets/decors/boite/vignette.jpg")
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.position = Vector2(120, 230)
	view.size = Vector2(693, 390)
	add_child(view)
	var said := [["Vagues", "Des agresseurs surgissent parmi les fêtards, de plus en plus nombreux."],
		["Vies", "%d au départ, une regagnée toutes les deux vagues." % Survie.LIVES],
		["Chargeur", "%d coups. Pour recharger, sortez l'arme de l'écran ; à la souris, clic droit ou R." % Survie.MAGAZINE],
		["Points", "%d par agresseur arrêté, plus pour la tête et la vitesse. Civil touché : %d." % [Survie.STOPPED, Survie.CIVILIAN]],
		["Série", "Tous les %d arrêts d'affilée, le multiplicateur monte, jusqu'à × %d. Un coup reçu l'annule." % [Survie.CHAIN, Survie.TOP]],
		["Son", "Le mieux est un casque filaire. Sur haut-parleurs, la musique est étouffée, et un tir parti pendant une détonation adverse peut se perdre."]]
	var outputs := {false: "Haut-parleurs", true: "Casque"}
	var cards := _row(660, Vector2(333, 78), outputs, Session.headphones, func(on): Session.headphones = on)
	for on in cards:
		cards[on].text = outputs[on]
		cards[on].add_theme_font_size_override("font_size", 28)
	var table := GridContainer.new()
	table.columns = 2
	table.position = Vector2(870, 222)
	table.add_theme_constant_override("h_separation", 30)
	table.add_theme_constant_override("v_separation", 18)
	add_child(table)
	for r in said:
		for i in 2:
			var l := Label.new()
			l.text = r[i]
			l.add_theme_font_size_override("font_size", 30 - 2 * i)
			l.add_theme_color_override("font_color", INK if i else ACCENT)
			l.custom_minimum_size.x = 740 if i else 150
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if i else TextServer.AUTOWRAP_OFF
			l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
			l.size_flags_vertical = SIZE_SHRINK_BEGIN
			table.add_child(l)

func _choose() -> void:
	var n := Decor.PLACES.size()
	var places := _row(290, Vector2((1680 - 26 * (n - 1)) / n, 270), Decor.PLACES, Session.place, func(p): Session.place = p)
	for p in places:
		var b: Button = places[p]
		b.text = Decor.PLACES[p]
		b.icon = load("res://assets/decors/%s/vignette.jpg" % p)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.add_theme_font_size_override("font_size", 24)
	if levels:
		var cards := _row(670, Vector2(542, 200), levels, Session.level, func(l): Session.level = l)
		for l in cards:
			_describe(cards[l], levels[l])

## Rangée de cartes, une par clé, dont une seule reste choisie. Renvoie clé -> bouton.
func _row(y: float, card: Vector2, keys: Dictionary, chosen: Variant, choose: Callable) -> Dictionary:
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
	var short := "%d événements" % level.events if level.has("events") else "%d à %d s pour réagir" % [roundi(Assaut.time_left(level, level.near)),
		roundi(Assaut.time_left(level, level.far))]
	for line in [[level.name, 28, INK], [short, 26, ACCENT], [level.about, 24, MUTED]]:
		var l := Label.new()
		l.text = line[0]
		l.add_theme_font_size_override("font_size", line[1])
		l.add_theme_color_override("font_color", line[2])
		box.add_child(l)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	text(TITLES[exercise], Vector2(120, 150), 64)
	if exercise == "survie":
		if Session.record > 0:
			text("Record : %s points" % Survie.spaced(Session.record), Vector2(700, 962), 40, GOOD)
	else:
		text("Lieu", Vector2(120, 250), 34, MUTED)
	if levels:
		text("Niveau", Vector2(120, 640), 34, MUTED)
	text("L : laser     T : lampe torche, dans les lieux sombres     Échap : menu", Vector2(120, size.y - 40), 24, MUTED)
