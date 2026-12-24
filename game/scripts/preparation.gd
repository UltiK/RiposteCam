extends ScreenBase
## Avant un exercice en 3D : choix du lieu et, s'il y en a, du niveau. Les choix sont gardés pour la fois suivante. Survie, Abri, Hall et
## le tir chronométré n'ont qu'un lieu : l'écran en donne les règles.

const TITLES := {"chrono": "Tir chronométré", "decision": "Décision", "assaut": "Attaque au couteau", "immersion": "Mode immersif", "survie": "Survie", "abri": "Abri", "hall": "Hall"}
const OUTPUTS := {false: "Haut-parleurs", true: "Casque"}
var exercise := "decision"
var levels := {}           # niveaux de l'exercice ; vide s'il n'en a pas

func _ready() -> void:
	exercise = get_meta("args", {}).get("exercise", exercise)
	levels = {"assaut": Assaut.LEVELS, "immersion": Immersion.LEVELS}.get(exercise, {})
	match exercise:
		"survie": _explain("boite", _survival_rules())
		"abri": _explain("sous_sol", _cover_rules())
		"hall":
			_picture("hall", Rect2(120, 215, 693, 316))
			var said := [_rules(_hall_rules(), Vector2(870, 212), 740, 28)]
			var refresh := func():
				said[0].queue_free()
				said[0] = _rules(_hall_rules(), Vector2(870, 212), 740, 28)
			var names := {}
			for l in Hall.LEVELS:
				names[l] = Hall.LEVELS[l].name
			_named(Vector2(120, 560), Vector2(213, 78), names, Session.level, func(l): Session.level = l; refresh.call())
			_named(Vector2(120, 664), Vector2(213, 78), Hall.MODES, Session.hall, func(k): Session.hall = k; refresh.call())
			_named(Vector2(120, 768), Vector2(333, 78), OUTPUTS, Session.headphones, func(on): Session.headphones = on)
		"chrono": _set_up()
		_: _choose()
	var start := Button.new()
	start.text = "Commencer"
	start.position = Vector2(120, 900)
	start.custom_minimum_size = Vector2(520, 96)
	start.add_theme_font_size_override("font_size", 40)
	dress(start, 12, true)
	start.pressed.connect(func(): goto.emit(exercise, {}))
	add_child(start)
	start.grab_focus()

func _explain(where: String, rules: Array) -> void:
	_picture(where, Rect2(120, 230, 693, 390))
	_rules(rules, Vector2(870, 222), 740, 30)
	_named(Vector2(120, 660), Vector2(333, 78), OUTPUTS, Session.headphones, func(on): Session.headphones = on)

func _cover_rules() -> Array:
	return [["Abri", "Un pilier, à un mètre devant vous. Penchez-vous à gauche ou à droite, comme en vrai : la vue suit votre tête. Droit, vous êtes à couvert."],
		["Adversaires", "%d, l'un après l'autre, embusqués plus loin : chacun sort, tire et se recache. Changez de côté si vous ne le voyez pas." % Abri.COUNT],
		["Danger", "S'il vous voit, il peut vous toucher. Une bande rouge, au bord de l'écran, signale que vous dépassez."],
		["Entre deux", "Écran noir : revenez droit et ne bougez plus, la séance reprend aussitôt."],
		["Caméra", "Elle doit voir votre tête et vos épaules, même penché. Sinon : flèches gauche et droite."],
		["Bilan", "Temps passé à découvert, sorties, tirs et coups reçus."]]

func _hall_rules() -> Array:
	var many := Hall.deck().size()
	var hard := Session.level != "decouverte"
	var first := ["Niveau", Hall.LEVELS[Session.level].about]
	var held := [["Prise d'otage", "Regardez et écoutez : ses gestes et sa voix disent ce qu'il va faire."],
		["Il va tirer", "Il menace, secoue l'otage, tourne son canon vers vous. Tirez quand il se découvre."],
		["Il se rend", "Il baisse la tête et l'arme, sa voix tremble. Ne tirez pas : ce serait une faute grave."],
		["L'otage lutte", "Il se débat et va s'échapper : attendez qu'il soit dégagé."]]
	var gun := ["Fusil", "Un complice arrive avec un fusil à pompe et vous vise : arrêtez-le d'abord, l'otage ensuite."]
	var trap := ["Pièges", "Un policier en civil porte un brassard rouge. Un agresseur peut lâcher son arme et se rendre."]
	if Session.hall == "otage":
		return [first, ["Situations", "%d, l'une après l'autre. Rien ne dit d'avance comment chacune finira." % many]] + held + [gun,
			["Tir manqué", "Il ne guette plus : il se découvre aussitôt et riposte."]]
	if Session.hall == "melange":
		return [first, ["Situations", "%d : la foule qui fuit, avec ou sans agresseur, ou une prise d'otage." % many]] + held + [gun] + ([trap] if hard else [])
	return [first, ["Situation", "Des tirs viennent d'éclater. Des gens se terrent, d'autres accourent de tous les côtés. %d situations, l'une après l'autre." % many],
		["Agresseur", "Il est parfois parmi eux, l'arme à la main ou cachée : pistolet, fusil à pompe, fusil d'assaut. Arrêtez-le avant qu'il tire."],
		["Civils", "En toucher un est une faute grave. Attention à ceux qui passent devant l'agresseur ou derrière lui."],
		["Ne pas tirer", "Parfois, personne n'est armé : un téléphone, des mains levées, des gens qui fuient."],
		trap if hard else ["Verdict", "Entre deux situations, l'écran noir dit ce qu'il en était."]]

func _survival_rules() -> Array:
	return [["Vagues", "Des agresseurs surgissent parmi les fêtards, de plus en plus nombreux."],
		["Vies", "%d au départ, une regagnée toutes les deux vagues." % Survie.LIVES],
		["Chargeur", "%d coups. Pour recharger, changez de chargeur, arme penchée, face à la caméra ; à la souris, clic droit ou R." % Chargeur.FULL],
		["Points", "%d par agresseur arrêté, plus pour la tête et la vitesse. Civil touché : %d." % [Survie.STOPPED, Survie.CIVILIAN]],
		["Série", "Tous les %d arrêts d'affilée, le multiplicateur monte, jusqu'à × %d. Un coup reçu l'annule." % [Survie.CHAIN, Survie.TOP]],
		["Son", "Le mieux est un casque filaire. Sur haut-parleurs, la musique est étouffée, et un tir parti pendant une détonation adverse peut se perdre."]]

## Tir chronométré : consigne, distance, nombre de passages, cartouches, son.
func _set_up() -> void:
	_picture("stand", Rect2(1200, 200, 600, 338))
	_rules([["Départ", "Arme à l'étui, ou canon baissé si les marqueurs gênent. Le bip vient 1 à 4 s après « Attention »."],
		["Points", "A : 5, C : 3, D : 1. Impact manquant, tir de trop ou rechargement oublié : -%d." % Cible.PENALTY],
		["Facteur", "Points divisés par le temps du dernier tir."],
		["Recharger", "Changez de chargeur, arme penchée sur le côté, face à la caméra ; à la souris, clic droit ou R."],
		["Son", "Deux tirs à moins de 0,2 s n'en font qu'un ; 0,15 s au casque filaire."]],
		Vector2(1200, 566), 436, 24)
	var orders := {}
	for k in Chrono.ORDERS:
		orders[k] = Chrono.ORDERS[k].name.replace("rechargez, ", "rechargez,\n")
	orders["hasard"] = "Au hasard"
	var cards := _named(Vector2(120, 236), Vector2(320, 104), orders, Session.order, func(k): Session.order = k, 3)
	var ranges := {}
	for d in Chrono.RANGES:
		ranges[d] = "%d m" % d
	_named(Vector2(120, 524), Vector2(184, 70), ranges, Session.range_m, func(d): Session.range_m = d)
	_named(Vector2(120, 658), Vector2(140, 70), {5: "5", 10: "10", 20: "20"}, Session.passes, func(n): Session.passes = n)
	var reload := func(on: bool) -> void:
		Session.reload = on
		cards.rechargement.disabled = not on
		if not on and Session.order == "rechargement":
			cards.hasard.button_pressed = true
	_named(Vector2(620, 658), Vector2(240, 70), {false: "Illimitées", true: "%d par chargeur" % Chargeur.FULL}, Session.reload, reload)
	reload.call(Session.reload)
	_named(Vector2(120, 792), Vector2(217, 70), OUTPUTS, Session.headphones, func(on): Session.headphones = on)
	_named(Vector2(620, 792), Vector2(240, 70), {false: "Aucun", true: "Barricade"}, Session.obstacle, func(on): Session.obstacle = on)

func _picture(where: String, r: Rect2) -> void:
	var view := TextureRect.new()
	view.texture = load("res://assets/decors/%s/vignette.jpg" % where)
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.position = r.position
	view.size = r.size
	add_child(view)

## Règles en deux colonnes : titre, explication large de « width ».
func _rules(said: Array, at: Vector2, width: float, font_size: int) -> GridContainer:
	var table := GridContainer.new()
	table.columns = 2
	table.position = at
	table.add_theme_constant_override("h_separation", font_size)
	table.add_theme_constant_override("v_separation", font_size / 2 + 3)
	add_child(table)
	for r in said:
		for i in 2:
			var l := Label.new()
			l.text = r[i]
			l.add_theme_font_size_override("font_size", font_size - 2 * i)
			l.add_theme_color_override("font_color", INK if i else ACCENT)
			l.custom_minimum_size.x = width if i else font_size * 5.0
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if i else TextServer.AUTOWRAP_OFF
			l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
			l.size_flags_vertical = SIZE_SHRINK_BEGIN
			table.add_child(l)
	return table

func _choose() -> void:
	var n := Decor.PLACES.size()
	var places := _row(Vector2(120, 290), Vector2((1680 - 26 * (n - 1)) / n, 270), Decor.PLACES, Session.place, func(p): Session.place = p)
	for p in places:
		var b: Button = places[p]
		b.text = Decor.PLACES[p]
		b.icon = load("res://assets/decors/%s/vignette.jpg" % p)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.add_theme_font_size_override("font_size", 24)
	if levels:
		var cards := _row(Vector2(120, 670), Vector2(542, 200), levels, Session.level, func(l): Session.level = l)
		for l in cards:
			_describe(cards[l], levels[l])

## Cartes qui portent simplement le nom de leur choix.
func _named(at: Vector2, card: Vector2, names: Dictionary, chosen: Variant, choose: Callable, columns := 9) -> Dictionary:
	var cards := _row(at, card, names, chosen, choose, columns)
	for k in names:
		cards[k].text = names[k]
		cards[k].autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cards[k].add_theme_font_size_override("font_size", 26)
	return cards

## Rangée de cartes, une par clé, dont une seule reste choisie. Renvoie clé -> bouton.
func _row(at: Vector2, card: Vector2, keys: Dictionary, chosen: Variant, choose: Callable, columns := 9) -> Dictionary:
	var row := GridContainer.new()
	row.columns = columns
	row.position = at
	row.add_theme_constant_override("h_separation", 26 if columns == 9 else 20)
	row.add_theme_constant_override("v_separation", 20)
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
	behind(exercise, .08)
	title(TITLES[exercise], Vector2(120, 150), 68)
	match exercise:
		"survie":
			if Session.record > 0:
				text("Record : %s points" % Survie.spaced(Session.record), Vector2(700, 962), 40, GOOD)
		"chrono":
			for l in [["Consigne", 120, 220], ["Distance de la cible", 120, 508], ["Passages", 120, 642], ["Cartouches", 620, 642], ["Son du jeu", 120, 776], ["Obstacle", 620, 776]]:
				text(l[0], Vector2(l[1], l[2]), 28, MUTED)
			var seems := Session.range_m * tan(deg_to_rad(Chrono.field(Session.range_m) / 2)) / tan(deg_to_rad(Stand3D.real_fov() / 2))
			if roundi(seems) > Session.range_m:
				text("plus haute que votre écran : elle paraîtra à %d m environ" % roundi(seems), Vector2(424, 508), 24, MUTED)
			var best := 0.0
			for port in (Barricade.PORTS.keys() if Session.obstacle else [""]):
				best = maxf(best, Session.bests.get(Chrono.record_key(Session.order, Session.range_m, port), 0.0))
			if best > 0.0:
				text("Meilleur facteur : " + num(best), Vector2(700, 962), 36, GOOD)
		"abri":
			var st: Dictionary = Tracker.status
			if st.get("calibrated", []) and not st.get("leant", true):
				text("Refaites la calibration : elle comprend maintenant des tirs penchés, sans lesquels la visée est décalée ici.",
						Vector2(120, 205), 28, BAD)
		"hall":
			pass
		_:
			text("Lieu", Vector2(120, 250), 34, MUTED)
	if levels:
		text("Niveau", Vector2(120, 640), 34, MUTED)
	text("L : laser     " + ("" if exercise in ["chrono", "abri", "hall"] else "T : lampe torche, dans les lieux sombres     ") + "Échap : menu", Vector2(120, size.y - 40), 24, MUTED)
