class_name Menu_
extends ScreenBase
## Accueil en trois onglets : les exercices, l'état du suivi et sa calibration, les réglages.

const TABS := {"entrainement": "Entraînement", "calibration": "Calibration", "parametres": "Paramètres"}
const EXERCISES := {
	"chrono": ["Tir chronométré", "Cible IPSC, au bip"],
	"precision": ["Précision", "Dix tirs, groupement et bougé"],
	"decision": ["Décision", "Menace ou non ?"],
	"assaut": ["Attaque au couteau", "Dégainer et l'arrêter à temps"],
	"immersion": ["Mode immersif", "Une ronde où tout peut arriver"],
	"survie": ["Survie", "Des vagues, un score"],
	"abri": ["Abri", "Penchez-vous pour voir et tirer"],
	"hall": ["Hall", "Un agresseur dans la foule"],
}
const CARD := Vector2(400, 300)
const WIDE := 542          # largeur d'un onglet
var tab := "entrainement"
var _buttons := {}
var _page: Control
var _fine := _dot(GOOD)
var _wrong := _dot(BAD)
var _worn := RegEx.create_from_string("(?i)casque|[ée]couteur|head(phone|set)|earphone|airpods|buds")
var _aloud := RegEx.create_from_string("(?i)haut-parleur|speaker|hdmi|display")

func _ready() -> void:
	tab = get_meta("args", {}).get("tab", tab)
	var group := ButtonGroup.new()
	for k in TABS:
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = k == tab
		b.text = TABS[k]
		b.position = Vector2(120 + 568 * _buttons.size(), 178)
		b.size = Vector2(WIDE, 76)
		b.add_theme_font_size_override("font_size", 34)
		dress(b)
		b.toggled.connect(func(on): if on: _show(k))
		add_child(b)
		_buttons[k] = b
	_show(tab)

func _show(k: String) -> void:
	tab = k
	if _page:
		_page.queue_free()
	_page = Control.new()
	_page.set_anchors_preset(PRESET_FULL_RECT)
	_page.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_page)
	call("_build_" + k)

# --- entraînement -------------------------------------------------------------------

func _build_entrainement() -> void:
	var grid := GridContainer.new()
	grid.columns = 4
	grid.position = Vector2(120, 290)
	grid.add_theme_constant_override("h_separation", 26)
	grid.add_theme_constant_override("v_separation", 26)
	_page.add_child(grid)
	for k in EXERCISES:
		var b := Button.new()
		b.custom_minimum_size = CARD
		dress(b)
		b.pressed.connect(func(): goto.emit("precision" if k == "precision" else "preparation", {"exercise": k}))
		grid.add_child(b)
		var view := TextureRect.new()
		view.texture = load("res://assets/menu/%s.jpg" % k)
		view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		view.texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		view.position = Vector2(6, 6)
		view.size = CARD - Vector2(12, 98)
		view.mouse_filter = MOUSE_FILTER_IGNORE
		b.add_child(view)
		for l in [[EXERCISES[k][0], 34, INK, 82], [EXERCISES[k][1], 23, MUTED, 40]]:
			var label := _label(l[0], l[1], l[2])
			label.position = Vector2(20, CARD.y - l[3])
			b.add_child(label)

# --- calibration --------------------------------------------------------------------

func _build_calibration() -> void:
	var box := VBoxContainer.new()
	box.position = Vector2(1256, 312)
	box.add_theme_constant_override("separation", 26)
	_page.add_child(box)
	for e in [["Calibrer", "calibration"], ["Vue 2D (test du suivi)", "vue2d"]]:
		var b := Button.new()
		b.text = e[0]
		b.custom_minimum_size = Vector2(WIDE, 110)
		b.add_theme_font_size_override("font_size", 36)
		dress(b)
		b.pressed.connect(func(): goto.emit(e[1], {}))
		box.add_child(b)
	for s in ["Calibrez à votre place de tir, au calme : cinq tirs à sec pour le son, puis neuf sur des cibles, droit, et six penché (trois à gauche, trois à droite).",
			"À refaire si vous changez de place, d'écran, de caméra, ou si vous touchez aux marqueurs."]:
		var l := _label(s, 25, MUTED)
		l.custom_minimum_size.x = WIDE
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(l)

# --- paramètres ---------------------------------------------------------------------

func _build_parametres() -> void:
	var left := _column(120)
	_heading(left, "Écran et place de tir")
	_spin(left, "Largeur visible de l'écran (cm)", Session.screen_w_cm, 20, 500, func(v): Session.screen_w_cm = v)
	_spin(left, "Distance du tireur (cm)", Session.distance_cm, 40, 600, func(v): Session.distance_cm = v)
	var n := DisplayServer.get_screen_count()
	if n > 1:      # une télé est branchée
		var screens := {}
		for i in n:
			screens[i + 1] = "Écran %d (%d × %d)" % [i + 1, DisplayServer.screen_get_size(i).x, DisplayServer.screen_get_size(i).y]
		_choice(left, "Afficher le jeu sur", screens, DisplayServer.window_get_current_screen() + 1, func(v):
			Session.monitor = v
			Session.show_on_monitor())
	_heading(left, "Suivi")
	_choice(left, "Mode de suivi", {"auto": "Automatique", "marqueurs": "Marqueurs", "photo": "Photo (sans marqueur)"}, Session.mode,
		func(v): Session.mode = v)
	_choice(left, "Sensibilité du micro", {"basse": "Basse", "normale": "Normale", "haute": "Haute"}, Session.sensitivity,
		func(v): Session.sensitivity = v)
	var right := _column(1010)
	_heading(right, "Son")
	_choice(right, "Son du jeu", {false: "Haut-parleurs", true: "Casque"}, Session.headphones, func(v): Session.headphones = v)
	_spin(right, "Volume des tirs (%)", Session.volume, 0, 100, func(v): Session.volume = v)
	_spin(right, "Volume de l'ambiance (%)", Session.ambience, 0, 100, func(v): Session.ambience = v)
	_choice(right, "Voix de l'instructeur", Sons.SPEAKERS, Session.voice, func(v):
		Session.voice = v
		Sons.say("pret"))      # pour l'entendre
	_heading(right, "Exercices")
	_choice(right, "Cartouches", {false: "Illimitées", true: "%d, puis recharger" % Chargeur.FULL}, Session.reload, func(v): Session.reload = v)
	_choice(right, "Point laser (L)", {true: "Oui", false: "Non"}, Session.laser, func(v): Session.laser = v)
	_choice(right, "Lampe torche, la nuit (T)", {true: "Oui", false: "Non"}, Session.torch, func(v): Session.torch = v)
	_choice(right, "Traces de sang", {true: "Oui", false: "Non"}, Session.blood, func(v): Session.blood = v)

func _column(x: float) -> GridContainer:
	var g := GridContainer.new()
	g.columns = 2
	g.position = Vector2(x, 290)
	g.add_theme_constant_override("h_separation", 24)
	g.add_theme_constant_override("v_separation", 10)
	_page.add_child(g)
	return g

func _label(t: String, font_size := 26, color := INK) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l

func _heading(parent: Node, t: String) -> void:
	var l := _label(t, 30, ACCENT)
	l.custom_minimum_size = Vector2(430, 64)
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	parent.add_child(l)
	parent.add_child(Control.new())

func _spin(parent: Node, title: String, value: float, lo: float, hi: float, setter: Callable) -> void:
	parent.add_child(_label(title))
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 0.1
	s.value = value
	s.custom_minimum_size = Vector2(330, 52)
	s.get_line_edit().add_theme_font_size_override("font_size", 26)
	s.value_changed.connect(func(v): setter.call(v); Session.save_settings())
	parent.add_child(s)

func _choice(parent: Node, title: String, names: Dictionary, value: Variant, setter: Callable) -> void:
	parent.add_child(_label(title))
	var o := OptionButton.new()
	o.custom_minimum_size = Vector2(330, 52)
	o.add_theme_font_size_override("font_size", 26)
	o.get_popup().add_theme_font_size_override("font_size", 26)
	for k in names:
		o.add_item(names[k])
	o.selected = names.keys().find(value)
	o.item_selected.connect(func(i): setter.call(names.keys()[i]); Session.save_settings())
	parent.add_child(o)

# --- état du suivi ------------------------------------------------------------------

## Chaque élément du suivi : nom, vrai s'il fonctionne, détail, vrai s'il est normal qu'il ne serve pas.
func _states() -> Array:
	var st: Dictionary = Tracker.status
	if not Tracker.connected:
		return [["Suivi", false, "non lancé : la souris remplace l'arme", false]]
	var seen: Dictionary = st.get("seen", {})
	var r := [["Suivi", true, "%d images/s, %s ms de calcul" % [st.get("fps", 0), num(st.get("compute_ms", 0.0), 1)], false]]
	for m in ["marqueurs", "photo"]:
		var off := Session.mode not in ["auto", m]
		var spare: bool = m == "photo" and seen.get("marqueurs", false)
		r.append(["Arme (%s)" % m, seen.get(m, false), "non utilisé" if off else ("en réserve" if spare else ""), off or spare])
	var mic: String = st.get("mic", "")
	r.append(["Micro", mic != "" and not st.get("wireless", false), "indisponible" if mic == "" else
		mic if not st.get("wireless", false) else mic + ", sans fil : choisissez celui de l'ordinateur", false])
	var out = st.get("speaker")
	if out is Dictionary:      # telle qu'elle était au lancement du suivi
		if out.wireless:
			r.append(["Sortie son", false, "sans fil, en retard : préférez un casque filaire", false])
		elif not Session.headphones and _worn.search(out.name):
			r.append(["Sortie son", false, "casque branché : mettez « Son du jeu » sur Casque", false])
		elif Session.headphones and _aloud.search(out.name):
			r.append(["Sortie son", false, "haut-parleurs : changez « Son du jeu », ou branchez le casque", false])
	r.append(["Son de vos tirs", st.get("learned", false), "appris" if st.get("learned", false) else "à apprendre avec ce micro : Calibrer", false])
	var done: Array = st.get("calibrated", [])
	r.append(["Calibration", not done.is_empty(), ", ".join(PackedStringArray(done)) if done else "à faire", false])
	return r

## Ce qui empêche de jouer normalement. L'arme n'est pas forcément devant la caméra quand on lit le menu.
func _trouble() -> Array:
	return _states().filter(func(s): return not s[1] and not s[3] and not s[0].begins_with("Arme"))

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	text("RiposteCam", Vector2(120, 122), 72)
	text("Stand d'entraînement", Vector2(568, 122), 30, MUTED)
	var trouble := _trouble()
	if tab == "calibration":
		var y := 352.0
		for s in _states():
			draw_circle(Vector2(132, y - 10), 10, GOOD if s[1] else (MUTED if s[3] else BAD))
			text(s[0], Vector2(164, y), 30)
			text(s[2], Vector2(470, y), 26, MUTED)
			y += 60
		text("Écran de %s cm de large, tireur à %d cm : corrigez dans Paramètres si ce n'est pas le cas." % [num(Session.screen_w_cm, 1), roundi(Session.distance_cm)],
			Vector2(120, 940), 26, MUTED)
	elif tab == "entrainement" and trouble:
		draw_circle(Vector2(132, 958), 10, BAD)
		text(trouble[0][0], Vector2(156, 967), 26)
		var w := ThemeDB.fallback_font.get_string_size(trouble[0][0], HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
		text(trouble[0][2], Vector2(180 + w, 967), 26, MUTED)
	text("Aucune bille ni gaz pendant les séances. L : laser pendant un exercice. Échap : quitter ou revenir au menu.", Vector2(120, size.y - 44), 24, MUTED)

## Pastille sur l'onglet Calibration, par-dessus le bouton : verte si tout va bien.
func _process(d: float) -> void:
	super(d)
	_buttons.calibration.icon = _fine if _trouble().is_empty() else _wrong

static func _dot(c: Color) -> Texture2D:
	var g := GradientTexture2D.new()
	g.width = 22
	g.height = 22
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(.5, .5)
	g.fill_to = Vector2(1, .5)
	g.gradient = Gradient.new()
	g.gradient.offsets = PackedFloat32Array([0, .86, 1])
	g.gradient.colors = PackedColorArray([c, c, Color(c, 0)])
	return g
