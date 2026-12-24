class_name Menu_
extends ScreenBase

var line_y := 0.0
var _worn := RegEx.create_from_string("(?i)casque|[ée]couteur|head(phone|set)|earphone|airpods|buds")
var _aloud := RegEx.create_from_string("(?i)haut-parleur|speaker|hdmi|display")

func _ready() -> void:
	var box := VBoxContainer.new()
	box.position = Vector2(140, 260)
	box.custom_minimum_size = Vector2(620, 0)
	box.add_theme_constant_override("separation", 12)
	add_child(box)
	for e in [["Précision", "precision"], ["Décision", "decision"], ["Attaque au couteau", "assaut"], ["Mode immersif", "immersion"], ["Survie", "survie"],
			["Vue 2D (test du suivi)", "vue2d"], ["Calibration", "calibration"]]:
		var b := Button.new()
		b.text = e[0]
		b.custom_minimum_size = Vector2(620, 74)
		b.add_theme_font_size_override("font_size", 34)
		var in_3d: bool = e[1] in ["decision", "assaut", "immersion", "survie"]
		b.pressed.connect(func(): goto.emit("preparation" if in_3d else e[1], {"exercise": e[1]}))
		box.add_child(b)
	var s := GridContainer.new()
	s.columns = 2
	s.position = Vector2(980, 212)
	s.add_theme_constant_override("h_separation", 24)
	s.add_theme_constant_override("v_separation", 8)
	add_child(s)
	_spin(s, "Largeur visible de l'écran (cm)", Session.screen_w_cm, 20, 500, func(v): Session.screen_w_cm = v)
	_spin(s, "Distance du tireur (cm)", Session.distance_cm, 40, 600, func(v): Session.distance_cm = v)
	_choice(s, "Mode de suivi", {"auto": "Automatique", "marqueurs": "Marqueurs", "photo": "Photo (sans marqueur)"}, Session.mode,
		func(v): Session.mode = v)
	_choice(s, "Sensibilité du micro", {"basse": "Basse", "normale": "Normale", "haute": "Haute"}, Session.sensitivity,
		func(v): Session.sensitivity = v)
	_spin(s, "Volume des tirs (%)", Session.volume, 0, 100, func(v): Session.volume = v)
	_spin(s, "Volume de l'ambiance (%)", Session.ambience, 0, 100, func(v): Session.ambience = v)
	_choice(s, "Son du jeu", {false: "Haut-parleurs", true: "Casque"}, Session.headphones, func(v): Session.headphones = v)
	_choice(s, "Traces de sang", {true: "Oui", false: "Non"}, Session.blood, func(v): Session.blood = v)

func _label(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", 26)
	return l

func _spin(parent: Node, title: String, value: float, lo: float, hi: float, setter: Callable) -> void:
	parent.add_child(_label(title))
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 0.1
	s.value = value
	s.custom_minimum_size = Vector2(200, 50)
	s.get_line_edit().add_theme_font_size_override("font_size", 26)
	s.value_changed.connect(func(v): setter.call(v); Session.save_settings())
	parent.add_child(s)

func _choice(parent: Node, title: String, names: Dictionary, value: Variant, setter: Callable) -> void:
	parent.add_child(_label(title))
	var o := OptionButton.new()
	o.add_theme_font_size_override("font_size", 26)
	for k in names:
		o.add_item(names[k])
	o.selected = names.keys().find(value)
	o.item_selected.connect(func(i): setter.call(names.keys()[i]); Session.save_settings())
	parent.add_child(o)

## idle : rien d'anormal à ce que ce ne soit pas actif, le point reste gris.
func _line(label: String, ok: bool, detail: String, idle := false) -> void:
	draw_circle(Vector2(992, line_y - 9), 9, GOOD if ok else (MUTED if idle else BAD))
	text(label, Vector2(1016, line_y), 26)
	text(detail, Vector2(1330, line_y), 24, MUTED)
	line_y += 44

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	text("RiposteCam", Vector2(140, 150), 72)
	text("Stand d'entraînement", Vector2(140, 200), 30, MUTED)
	line_y = 716.0
	var st: Dictionary = Tracker.status
	if not Tracker.connected:
		_line("Suivi", false, "non lancé : la souris remplace l'arme")
	else:
		var seen: Dictionary = st.get("seen", {})
		_line("Suivi", true, "%d images/s, %.1f ms de calcul" % [st.get("fps", 0), st.get("compute_ms", 0.0)])
		for m in ["marqueurs", "photo"]:
			var off := Session.mode not in ["auto", m]
			var spare: bool = m == "photo" and seen.get("marqueurs", false)
			_line("Arme (%s)" % m, seen.get(m, false), "non utilisé" if off else ("en réserve" if spare else ""), off or spare)
		var mic: String = st.get("mic", "")
		_line("Micro", mic != "" and not st.get("wireless", false), "indisponible" if mic == "" else
			mic if not st.get("wireless", false) else mic + ", sans fil : choisissez celui de l'ordinateur")
		var out = st.get("speaker")
		if out is Dictionary:      # telle qu'elle était au lancement du suivi
			if out.wireless:
				_line("Sortie son", false, "sans fil, en retard : préférez un casque filaire")
			elif not Session.headphones and _worn.search(out.name):
				_line("Sortie son", false, "casque branché : mettez « Son du jeu » sur Casque")
			elif Session.headphones and _aloud.search(out.name):
				_line("Sortie son", false, "haut-parleurs : changez « Son du jeu », ou branchez le casque")
		_line("Son de vos tirs", st.get("learned", false), "appris" if st.get("learned", false) else "à apprendre avec ce micro : Calibration")
		_line("Calibration", not st.get("calibrated", []).is_empty(), ", ".join(PackedStringArray(st.get("calibrated", []))))
	text("Aucune bille ni gaz pendant les séances. L : laser pendant un exercice. Échap : quitter ou revenir au menu.", Vector2(140, size.y - 60), 24, MUTED)
