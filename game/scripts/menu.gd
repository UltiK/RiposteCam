class_name Menu_
extends ScreenBase
## Accueil en trois lignes : s'entraîner, calibrer, régler. Chacune ouvre sa page ; Échap ramène à l'accueil.

const PAGES := {
	"entrainement": ["S'entraîner", "Huit exercices, du stand à la prise d'otage", "cible", "hall"],
	"calibration": ["Calibration", "État du suivi, visée et son de vos tirs", "calibrage", "precision"],
	"parametres": ["Paramètres", "Périphériques, écran, suivi, son, exercices", "reglages", "decision"],
}
## nom, résumé, description, ce qu'il travaille
const EXERCISES := {
	"chrono": ["Tir chronométré", "Cible IPSC, au bip", "Au bip, dégainez et tirez : une cible IPSC, de 5 à 25 m, avec rechargement ou derrière une barricade.", "Vitesse, points"],
	"precision": ["Précision", "Dix tirs, groupement et bougé", "Dix tirs sans limite de temps. Le bilan montre le groupement et ce que fait l'arme au moment du lâcher.", "Visée, lâcher"],
	"decision": ["Décision", "Menace ou non ?", "Une personne sort quelque chose : une arme, un téléphone, ou rien. Tirez seulement si vous êtes menacé.", "Jugement"],
	"assaut": ["Attaque au couteau", "Dégainer et l'arrêter à temps", "Un homme au couteau court vers vous, ou s'arrête. Quelques secondes pour dégainer et l'arrêter.", "Vitesse, jugement"],
	"immersion": ["Mode immersif", "Une ronde où tout peut arriver", "Vous surveillez un lieu où des gens vont et viennent. Il ne se passe rien, jusqu'au moment où.", "Attention, jugement"],
	"survie": ["Survie", "Des vagues, un score", "La sortie d'une boîte de nuit. Des agresseurs surgissent parmi les fêtards, de plus en plus nombreux.", "Vitesse, endurance"],
	"abri": ["Abri", "Penchez-vous pour voir et tirer", "Un pilier devant vous. Penchez-vous, comme en vrai : la vue suit votre tête. S'il vous voit, il tire.", "Couverture, posture"],
	"hall": ["Hall", "Foule en panique, prise d'otage", "Des tirs éclatent dans un hall. Qui est armé, qui va tirer, qui se rend ? Regardez, écoutez, choisissez votre priorité.", "Jugement, priorité"],
}
const SECTIONS := {"peripheriques": ["Périphériques", "camera"], "ecran": ["Écran et place", "ecran"], "suivi": ["Suivi", "suivi"],
	"son": ["Son", "son"], "exercices": ["Exercices", "exercices"]}
const TURNS := {0: "Droite", 90: "Tournée d'un quart de tour à droite", 180: "Retournée", 270: "Tournée d'un quart de tour à gauche"}
const FRAME := Rect2(560, 200, 1240, 770)     # cadre de droite, page Paramètres
const VIEW := Rect2(1130, 250, 620, 349)      # image de la caméra
const LOOK := 3.0          # s entre deux recherches de périphériques
const FADE := 2.6          # par s, passage d'une photo à l'autre
var tab := "accueil"
var section := "peripheriques"
var exercise := "chrono"
var _rows := {}
var _page: Control
var _part: Control         # réglages de la section ouverte
var _lists := {}           # section Périphériques : genre -> [liste, noms, choix montré]
var _looked := -10.0
var _loud := -60.0         # dB, niveau du micro montré
var _photo := ""           # photo de fond, et la précédente qui s'efface
var _before := ""
var _fade := 1.0
var _open := 0.0           # la page qui s'ouvre glisse et s'éclaire
var _veil := {}
var _worn := RegEx.create_from_string("(?i)casque|[ée]couteur|head(phone|set)|earphone|airpods|buds")
var _radio := RegEx.create_from_string("(?i)airpods|buds|beats|bluetooth|sans fil|wireless|bose|jabra|shokz|openrun|\\bw[hf]-")
var _aloud := RegEx.create_from_string("(?i)haut-parleur|speaker|hdmi|display")

func _ready() -> void:
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var args: Dictionary = get_meta("args", {})
	exercise = args.get("exercise", exercise)
	Session.screen_changed.connect(func(): if tab == "parametres" and section == "ecran": _set_section(section))
	_show(args.get("tab", tab))

## Échap : revient à l'accueil. Faux si l'on y est déjà.
func back() -> bool:
	if tab == "accueil":
		return false
	_show("accueil", tab)
	return true

## from : la ligne de l'accueil d'où l'on revient, pour la garder choisie.
func _show(k: String, from := "entrainement") -> void:
	if k in SECTIONS:
		section = k
		k = "parametres"
	tab = k
	_lists = {}
	_rows = {}
	_open = 0.0
	if _page:
		_page.queue_free()
	_page = _layer(self)
	if tab != "accueil":
		var b := Rangee.new("Accueil", "", "retour")
		b.toggle_mode = false
		b.position = Vector2(1570, 78)
		b.size = Vector2(230, 64)
		b.pressed.connect(back)
		_page.add_child(b)
	call("_build_" + tab)
	var first: Rangee = _rows.get(from if tab == "accueil" else (exercise if tab == "entrainement" else section), _rows.values()[0] if _rows else null)
	if first:
		first.grab_focus.call_deferred()

func _layer(parent: Node) -> Control:
	var c := Control.new()
	c.set_anchors_preset(PRESET_FULL_RECT)
	c.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(c)
	return c

## Une ligne de liste ; seen : ce qu'il faut faire quand elle est survolée ou choisie au clavier.
func _row(k: String, line: Rangee, r: Rect2, pressed: Callable, seen := Callable()) -> Rangee:
	line.position = r.position
	line.size = r.size
	line.pressed.connect(pressed)
	if seen.is_valid():
		line.focus_entered.connect(seen)
	_page.add_child(line)
	_rows[k] = line
	return line

func _back_to(photo: String) -> void:
	if photo != _photo:
		_before = _photo
		_photo = photo
		_fade = 0.0 if _before else 1.0

# --- accueil ------------------------------------------------------------------------

func _build_accueil() -> void:
	for k in PAGES:
		var p: Array = PAGES[k]
		var line := Rangee.new(p[0], p[1], p[2])
		line.tall = true
		_row(k, line, Rect2(120, 372 + 172 * _rows.size(), 760, 148), _show.bind(k), _back_to.bind(p[3]))

# --- s'entraîner --------------------------------------------------------------------

func _build_entrainement() -> void:
	for k in EXERCISES:
		_row(k, Rangee.new(EXERCISES[k][0], EXERCISES[k][1]), Rect2(120, 196 + 98 * _rows.size(), 560, 86),
			func(): goto.emit("precision" if k == "precision" else "preparation", {"exercise": k}),
			func(): exercise = k; _back_to(k))

# --- calibration --------------------------------------------------------------------

func _build_calibration() -> void:
	_back_to("precision")
	var box := VBoxContainer.new()
	box.position = Vector2(1206, 250)
	box.add_theme_constant_override("separation", 26)
	_page.add_child(box)
	for e in [["Calibrer", "calibration"], ["Débogage du suivi", "vue2d"]]:
		var b := Button.new()
		b.text = e[0]
		b.custom_minimum_size = Vector2(544, 104)
		b.add_theme_font_size_override("font_size", 36)
		dress(b, 12, e[1] == "calibration")
		b.pressed.connect(func(): goto.emit(e[1], {}))
		box.add_child(b)
		if e[1] == "calibration":
			b.grab_focus.call_deferred()
	for s in ["Calibrez à votre place de tir, au calme : cinq tirs à sec pour le son, puis neuf sur des cibles, droit, et six penché (trois à gauche, trois à droite).",
			"À refaire si vous changez de place ou d'écran, si la caméra bouge, ou si vous touchez aux marqueurs. Chaque caméra et chaque écran gardent la leur."]:
		var l := _label(s, 25, MUTED)
		l.custom_minimum_size.x = 544
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(l)

# --- paramètres ---------------------------------------------------------------------

func _build_parametres() -> void:
	_back_to("decision")
	var group := ButtonGroup.new()
	for k in SECTIONS:
		var line := Rangee.new(SECTIONS[k][0], "", SECTIONS[k][1])
		line.toggle_mode = true
		line.button_group = group
		line.button_pressed = k == section
		_row(k, line, Rect2(120, 200 + 98 * _rows.size(), 400, 84), func(): _rows[k].button_pressed = true)
		line.toggled.connect(func(on): if on: _set_section(k))
	_set_section(section)

func _set_section(k: String) -> void:
	section = k
	_lists = {}
	if _part:
		_part.queue_free()
	_part = _layer(_page)
	call("_set_" + k)

func _set_ecran() -> void:
	var g := _column()
	_spin(g, "Largeur visible de l'écran (cm)", Session.screen_w_cm, 20, 500, func(v): Session.measured(v, Session.distance_cm))
	_spin(g, "Distance du tireur (cm)", Session.distance_cm, 40, 600, func(v): Session.measured(Session.screen_w_cm, v))
	var n := DisplayServer.get_screen_count()
	if n > 1:      # une télé est branchée
		var screens := {}
		for i in n:
			screens[i + 1] = "Écran %d (%d × %d)" % [i + 1, DisplayServer.screen_get_size(i).x, DisplayServer.screen_get_size(i).y]
		_choice(g, "Afficher le jeu sur", screens, DisplayServer.window_get_current_screen() + 1, func(v):
			Session.monitor = v
			Session.show_on_monitor())
	_choice(g, "Rendu des images", {"simple": "Simple", "avance": "Avancé (à essayer)"}, "avance" if Decor.advanced() else "simple",
		Session.use_render)
	_advice("Mesurez l'image elle-même, sans le bord de l'écran, et la distance entre l'écran et vos yeux. La taille des personnages et des cibles en dépend. Après un changement, refaites la calibration. Chaque écran garde ses mesures et sa calibration. Changer le rendu ferme puis rouvre le jeu ; gardez le simple si vos tirs vous semblent en retard.")

func _set_suivi() -> void:
	var g := _column()
	_choice(g, "Mode de suivi", {"auto": "Automatique", "marqueurs": "Marqueurs", "photo": "Photo (sans marqueur)"}, Session.mode,
		func(v): Session.mode = v)
	_choice(g, "Sensibilité du micro", {"basse": "Basse", "normale": "Normale", "haute": "Haute"}, Session.sensitivity,
		func(v): Session.sensitivity = v)
	_advice("Automatique : les marqueurs quand la caméra les voit, la photo sinon. Montez la sensibilité si des tirs se perdent, baissez-la si des bruits comptent comme des tirs.")

func _set_son() -> void:
	var g := _column()
	_choice(g, "Son du jeu", {false: "Haut-parleurs", true: "Casque"}, Session.headphones, func(v): Session.headphones = v)
	_spin(g, "Volume des tirs (%)", Session.volume, 0, 100, func(v): Session.volume = v)
	_spin(g, "Volume de l'ambiance et des voix (%)", Session.ambience, 0, 100, func(v): Session.ambience = v)
	_choice(g, "Voix de l'instructeur", Sons.SPEAKERS, Session.voice, func(v):
		Session.voice = v
		Sons.say("pret"))      # pour l'entendre
	_advice("Le mieux est un casque filaire : vos tirs restent bien reconnus pendant les détonations du jeu. Le choix de l'appareil se fait dans Périphériques.")

func _set_exercices() -> void:
	var g := _column()
	_choice(g, "Cartouches", {false: "Illimitées", true: "%d, puis recharger" % Chargeur.FULL}, Session.reload, func(v): Session.reload = v)
	_choice(g, "Point laser (L)", {true: "Oui", false: "Non"}, Session.laser, func(v): Session.laser = v)
	_choice(g, "Lampe torche, la nuit (T)", {true: "Oui", false: "Non"}, Session.torch, func(v): Session.torch = v)
	_choice(g, "Traces de sang", {true: "Oui", false: "Non"}, Session.blood, func(v): Session.blood = v)
	_advice("L et T changent aussi le laser et la lampe pendant un exercice.")

func _column() -> GridContainer:
	var g := GridContainer.new()
	g.columns = 2
	g.position = FRAME.position + Vector2(50, 110)
	g.add_theme_constant_override("h_separation", 40)
	g.add_theme_constant_override("v_separation", 22)
	_part.add_child(g)
	return g

## Conseil en bas du cadre.
func _advice(t: String) -> void:
	var l := _label(t, 25, MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART      # avant la taille : sinon la ligne entière l'élargit
	l.position = Vector2(FRAME.position.x + 50, FRAME.end.y - 170)
	l.size = Vector2(FRAME.size.x - 100, 130)
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_part.add_child(l)

# --- périphériques ------------------------------------------------------------------

func _set_peripheriques() -> void:
	var g := VBoxContainer.new()
	g.position = Vector2(FRAME.position.x + 50, 290)
	g.add_theme_constant_override("separation", 4)
	_part.add_child(g)
	for e in [["camera", "Caméra", func(v): Tracker.send({"cmd": "camera", "name": v})],
			["turn", "Image de la caméra", func(v): Tracker.send({"cmd": "rotation", "value": v})],
			["mic", "Micro", func(v): Tracker.send({"cmd": "mic", "name": v})],
			["output", "Sortie son", func(v): Session.output = v; Session.save_settings(); Session.use_output()]]:
		g.add_child(_label(e[1], 23, MUTED))
		var o := OptionButton.new()
		o.custom_minimum_size = Vector2(470, 58)
		o.clip_text = true
		o.add_theme_font_size_override("font_size", 26)
		o.get_popup().add_theme_font_size_override("font_size", 26)
		o.item_selected.connect(func(i): e[2].call(_lists[e[0]][1][i]))
		g.add_child(o)
		var gap := Control.new()
		gap.custom_minimum_size.y = 6
		g.add_child(gap)
		_lists[e[0]] = [o, [], null]
	var b := Button.new()
	b.text = "Essayer le son"
	b.position = Vector2(FRAME.position.x + 50, 718)
	b.custom_minimum_size = Vector2(260, 62)
	b.add_theme_font_size_override("font_size", 26)
	dress(b)
	b.pressed.connect(Sons.sample)
	_part.add_child(b)
	_looked = -10.0
	_fill_lists()

## Tient les listes à jour, sauf celle qui est ouverte.
func _fill_lists() -> void:
	var st: Dictionary = Tracker.status
	var plugged := func(names: Array, now: String) -> Dictionary:
		var d := {}
		for n in names:
			d[n] = n
		if now and not now in d:
			d[now] = now + (" (débranché)" if names else "")
		return d
	_fill("camera", plugged.call(Tracker.devices.cameras, st.get("camera", "")), st.get("camera", ""), Tracker.connected and not st.get("opening", false))
	_fill("turn", TURNS, int(st.get("rotation", 0)), Tracker.connected and st.get("camera", "") != "")
	var wanted: String = st.get("mic_wanted", "")
	_fill("mic", {"": "Automatique"}.merged(plugged.call(Tracker.devices.mics, wanted)), wanted, Tracker.connected)
	_fill("output", {"": "Celle du système"}.merged(plugged.call(Session.outputs(), Session.output)), Session.output, true)

func _fill(kind: String, names: Dictionary, value: Variant, on: bool) -> void:
	var l: Array = _lists[kind]
	var o: OptionButton = l[0]
	o.disabled = not on
	if o.get_popup().visible or (l[1] == names.keys() and is_same(l[2], value) and o.item_count and o.get_item_text(0) == names.values()[0]):
		return
	if l[1] != names.keys() or not o.item_count or range(o.item_count).any(func(i): return o.get_item_text(i) != names.values()[i]):
		o.clear()
		for k in names:
			o.add_item(names[k])
		l[1] = names.keys()
	l[2] = value
	o.selected = l[1].find(value)

func _draw_peripheriques() -> void:
	var st: Dictionary = Tracker.status
	Regard.paint(self, VIEW)
	var notes := []
	if not Tracker.connected:
		notes.append(["Suivi non lancé : seule la sortie son se règle ici.", ACCENT])
	elif st:
		if st.get("problem", ""):
			notes.append([st.problem, BAD])
		if st.get("camera", ""):
			var s: Array = st.get("size", [0, 0])
			notes.append(["%s : %d × %d, %d images/s" % [st.camera, s[0], s[1], st.get("fps", 0)], INK])
			if s[1] > s[0]:
				notes.append(["Image en hauteur : couchez plutôt le téléphone.", ACCENT])
			notes.append(["La tête doit être en haut. Sinon, changez « Image de la caméra ».", MUTED])
			if not st.get("calibrated", []):
				notes.append(["Calibration à faire avec cette caméra.", ACCENT])
	var y := VIEW.end.y + 42
	for n in notes:
		text(n[0], Vector2(VIEW.position.x, y), 23, n[1])
		y += 34
	# Micro et sortie son, sous les listes.
	var x := FRAME.position.x + 50
	var wide := FRAME.size.x - 100
	y = 836.0
	if Tracker.connected:
		var mic: String = st.get("mic", "")
		text("Micro : %s" % (mic if mic else "indisponible"), Vector2(x, y), 24, INK if mic else BAD)
		_gauge(Rect2(x, y + 16, wide, 12), clampf((_loud + 60) / 60, 0, 1), GOOD if _loud < -1 else BAD)
		y += 66
		if st.get("wireless", false):
			text("Micro sans fil : tirs en retard et étouffés. Préférez celui de l'ordinateur.", Vector2(x, y), 24, BAD)
			y += 36
		elif mic and not st.get("learned", false):
			text("Son de vos tirs à apprendre avec ce micro : Calibration.", Vector2(x, y), 24, ACCENT)
			y += 36
	for s in _output_trouble():
		text("Sortie son " + s, Vector2(x, y), 24, BAD)

## Ce qui cloche avec la sortie son, s'il y a lieu.
func _output_trouble() -> Array:
	var out = Tracker.status.get("speaker")
	var name: String = Session.output if Session.output in Session.outputs() else (out.name if out is Dictionary else "")
	if name == "":
		return []
	if _radio.search(name) or (out is Dictionary and out.name == name and out.wireless):
		return ["sans fil, en retard : préférez un casque filaire"]
	if not Session.headphones and _worn.search(name):
		return ["au casque : mettez « Son du jeu » sur Casque, dans Paramètres, Son"]
	if Session.headphones and _aloud.search(name):
		return ["sur haut-parleurs : changez « Son du jeu », dans Paramètres, Son"]
	return []

func _label(t: String, font_size := 26, color := INK) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l

func _spin(parent: Node, title: String, value: float, lo: float, hi: float, setter: Callable) -> void:
	var name_ := _label(title, 28)
	name_.custom_minimum_size.x = 640
	parent.add_child(name_)
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 1.0 if hi == 100 else 0.1
	s.value = value
	s.custom_minimum_size = Vector2(400, 60)
	s.get_line_edit().add_theme_font_size_override("font_size", 26)
	s.value_changed.connect(func(v): setter.call(v); Session.save_settings())
	parent.add_child(s)

func _choice(parent: Node, title: String, names: Dictionary, value: Variant, setter: Callable) -> void:
	var name_ := _label(title, 28)
	name_.custom_minimum_size.x = 640
	parent.add_child(name_)
	var o := OptionButton.new()
	o.custom_minimum_size = Vector2(400, 60)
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
	var cam: String = st.get("camera", "")
	if st.has("camera"):
		r.append(["Caméra", cam != "" and st.get("problem", "") == "", st.problem if st.get("problem", "") else (cam if cam else "ouverture en cours"), st.get("opening", false)])
	for m in ["marqueurs", "photo"]:
		var off := Session.mode not in ["auto", m]
		var spare: bool = m == "photo" and seen.get("marqueurs", false)
		r.append(["Arme (%s)" % m, seen.get(m, false), "non utilisé" if off else ("en réserve" if spare else ""), off or spare])
	var mic: String = st.get("mic", "")
	r.append(["Micro", mic != "" and not st.get("wireless", false), "indisponible" if mic == "" else
		mic if not st.get("wireless", false) else mic + ", sans fil : voir Paramètres, Périphériques", false])
	for s in _output_trouble():
		r.append(["Sortie son", false, s, false])
	if _new_screen():
		r.append(["Écran", false, "nouveau, largeur à donner : Paramètres, Écran et place", false])
	r.append(["Son de vos tirs", st.get("learned", false), "appris" if st.get("learned", false) else "à apprendre avec ce micro : Calibrer", false])
	var done: Array = st.get("calibrated", [])
	r.append(["Calibration", not done.is_empty(), ", ".join(PackedStringArray(done)) if done else "à faire", false])
	return r

func _new_screen() -> bool:
	return Session.screen != "" and Session.screen not in Session.screens

## Ce qui empêche de jouer normalement. L'arme n'est pas forcément devant la caméra quand on lit le menu.
func _trouble() -> Array:
	return _states().filter(func(s): return not s[1] and not s[3] and not s[0].begins_with("Arme"))

func _draw() -> void:
	_background()
	var trouble := _trouble()
	var slide := Vector2(0, 14 * (1.0 - smoothstep(0, 1, _open)))
	match tab:
		"accueil":
			title("RiposteCam", Vector2(116, 232), 118)
			text("Stand d'entraînement", Vector2(122, 290), 34, Color("c3ccd8"))
			_state_line(trouble, Vector2(120, 936))
		"entrainement":
			title("S'entraîner", Vector2(120, 134), 76)
			var e: Array = EXERCISES[exercise]
			title(e[0], Vector2(780, 800) + slide, 82)
			draw_multiline_string(ThemeDB.fallback_font, Vector2(782, 852) + slide, e[2], HORIZONTAL_ALIGNMENT_LEFT, 1000, 30, -1, Color("d5dce5"))
			_tag("À travailler : " + e[3].to_lower(), Vector2(782, 922) + slide)
			if trouble:
				_tag(trouble[0][0] + " " + trouble[0][2], Vector2(782, 176), BAD)
		"calibration":
			title("Calibration", Vector2(120, 134), 76)
			panel(Rect2(120, 200, 1000, 770))
			panel(Rect2(1156, 200, 644, 770))
			var y := 276.0
			var states := _states()
			for s in states:
				var c := GOOD if s[1] else (MUTED if s[3] else BAD)
				draw_circle(Vector2(176, y - 9), 17, Color(c, .16), true, -1, true)
				draw_circle(Vector2(176, y - 9), 8, c, true, -1, true)
				text(s[0], Vector2(212, y), 29)
				text(s[2], Vector2(486, y), 25, MUTED, HORIZONTAL_ALIGNMENT_LEFT, 600)
				y += minf(68.0, 560.0 / states.size())
				draw_line(Vector2(170, y - 42), Vector2(1070, y - 42), Color(1, 1, 1, .06), 1.0)
			text("Écran de %s cm de large, tireur à %d cm. Sinon : Paramètres, Écran et place." % [num(Session.screen_w_cm, 1), roundi(Session.distance_cm)],
				Vector2(170, 926), 25, MUTED)
		"parametres":
			title("Paramètres", Vector2(120, 134), 76)
			panel(FRAME)
			title(SECTIONS[section][0], FRAME.position + Vector2(50, 64), 38)
			if section == "peripheriques":
				_draw_peripheriques()
			elif section == "ecran" and _new_screen():
				text("Écran nouveau : donnez sa largeur, puis calibrez.", FRAME.position + Vector2(400, 62), 26, ACCENT)
	text("Aucune bille ni gaz pendant les séances. Pendant un exercice, L : laser, B : débogage. Échap : %s." % ("quitter" if tab == "accueil" else "accueil"),
		Vector2(120, size.y - 44), 23, Color(MUTED, .85))

## Photo du choix en cours, qui avance très lentement, assombrie là où sont les textes.
func _background() -> void:
	behind()
	var now := Tracker.now()
	var full := 1.0 if tab in ["accueil", "entrainement"] else .15
	for p in [[_before, 1.0], [_photo, smoothstep(0, 1, _fade)]]:
		if p[0] and not (p[0] == _before and _fade >= 1.0):
			var grow := size * (.02 + .012 * sin(now * .16))
			draw_texture_rect(picture(p[0]), Rect2(-grow, size + 2 * grow), false, Color(1, 1, 1, p[1] * full))
	for v in [["left", Vector2(0, 0), Vector2(1, 0), [[0, .94], [.34, .80], [.60, .16], [1, .10]]], ["low", Vector2(0, 0), Vector2(0, 1), [[0, .42], [.22, .0], [.58, .0], [.86, .84], [1, .94]]]]:
		if not _veil.has(v[0]):
			var g := GradientTexture2D.new()
			g.width = 256
			g.height = 256
			g.fill_from = v[1]
			g.fill_to = v[2]
			g.gradient = Gradient.new()
			g.gradient.offsets = PackedFloat32Array(v[3].map(func(q): return q[0]))
			g.gradient.colors = PackedColorArray(v[3].map(func(q): return Color(.035, .045, .06, q[1])))
			_veil[v[0]] = g
		draw_texture_rect(_veil[v[0]], Rect2(Vector2.ZERO, size), false)

## Petite étiquette arrondie.
func _tag(t: String, at: Vector2, c := ACCENT) -> void:
	var w := ThemeDB.fallback_font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
	var base := Color(.05, .06, .08, .8)
	Plaque.of({"top": base.lerp(c, .28), "bottom": base.lerp(c, .14), "light": Color(c, .7), "dark": Color(c, .25), "radius": 22.0, "halo": 0}).draw(get_canvas_item(), Rect2(at, Vector2(w + 44, 44)))
	text(t, at + Vector2(22, 31), 24, INK)

func _state_line(trouble: Array, at: Vector2) -> void:
	var c := BAD if trouble else GOOD
	var t: String = trouble[0][0] + " " + trouble[0][2] if trouble else "Caméra, micro et calibration : tout est prêt"
	_tag(t, at, c)

func _gauge(r: Rect2, part: float, c: Color) -> void:
	Plaque.of({"top": Color(0, 0, 0, .45), "bottom": Color(0, 0, 0, .25), "light": Color(0, 0, 0, .3), "dark": Color(1, 1, 1, .15), "radius": 6.0, "halo": 0}).draw(get_canvas_item(), r)
	if part > .01:
		Plaque.of({"top": c.lightened(.25), "bottom": c, "edge": 0.0, "radius": 6.0, "halo": 6, "drop": 0.0, "shade": Color(c, .3)}).draw(get_canvas_item(), Rect2(r.position, Vector2(maxf(r.size.x * part, 12), r.size.y)))

func _process(d: float) -> void:
	super(d)
	_fade = minf(_fade + d * FADE, 1.0)
	_open = minf(_open + d * 5, 1.0)
	_page.modulate.a = smoothstep(0, 1, _open)
	if tab == "parametres" and section == "peripheriques":
		Tracker.watch()
		if Tracker.now() - _looked > LOOK:
			_looked = Tracker.now()
			Tracker.look()
		_loud = maxf(float(Tracker.view.get("level", -60.0)), _loud - 40 * d)
		_fill_lists()
	if tab == "accueil":
		var mark := 1 if _trouble().is_empty() else -1
		if _rows.calibration.mark != mark:
			_rows.calibration.mark = mark
			_rows.calibration.queue_redraw()
