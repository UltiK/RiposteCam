extends ScreenBase
## Bilan de la dernière séance, puis la suite : recommencer, ou changer de niveau pour l'attaque au couteau.

const SHUT := 1.0          # s, boutons inactifs : à la souris, un dernier tir ne doit pas les déclencher
var r := {}
var verdict := []          # ce que la séance donne pour le niveau : phrase et couleur

func _ready() -> void:
	r = Session.last
	if r.is_empty():
		return
	var row := HBoxContainer.new()
	row.position = Vector2(120, 900)
	row.add_theme_constant_override("separation", 26)
	add_child(row)
	_action(row, "Recommencer", Session.level)
	if r.has("level"):
		_judge(row)
	create_tween().tween_callback(func():
		for b in row.get_children():
			b.disabled = false
		row.get_child(-1).grab_focus()).set_delay(SHUT)

## Conseille le niveau suivant après 5 attaques arrêtées sans tir à tort, le précédent si moins de 2 l'ont été.
func _judge(row: HBoxContainer) -> void:
	var levels: Array = Assaut.LEVELS.keys()
	var i := levels.find(r.level)
	var d := _tally()
	var stopped: int = d.n["touchée"]
	var said := ("%d attaques arrêtées sur %d" if stopped > 1 else "%d attaque arrêtée sur %d") % [stopped, d.threats]
	if stopped >= 5 and d.n["erreur"] == 0:
		if i + 1 < levels.size():
			var up: String = Assaut.LEVELS[levels[i + 1]].name
			verdict = [said + ", sans tir à tort : passez au niveau " + up, ACCENT]
			_action(row, "Niveau suivant : " + up, levels[i + 1])
		else:
			verdict = [said + ", sans tir à tort : niveau %s réussi" % Assaut.LEVELS[r.level].name, GOOD]
	elif stopped < 2 and i > 0:
		var down: String = Assaut.LEVELS[levels[i - 1]].name
		verdict = ["%s : le niveau %s laisse plus de temps pour dégainer" % [said, down], ACCENT]
		_action(row, "Niveau précédent : " + down, levels[i - 1])
	else:
		verdict = ["Objectif : 5 attaques arrêtées sur %d, sans tir à tort" % d.threats, MUTED]

func _action(row: HBoxContainer, title: String, level: String) -> void:
	var b := Button.new()
	b.text = title
	b.disabled = true
	b.custom_minimum_size = Vector2(360, 84)
	b.add_theme_font_size_override("font_size", 32)
	dress(b, 28)
	b.pressed.connect(func():
		Session.level = level
		Session.save_settings()
		goto.emit(r.mode, r))
	row.add_child(b)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	if r.is_empty():
		centered("Aucune séance à afficher", size.y * .5)
	elif r.mode == "precision":
		_precision()
	elif r.mode == "assaut":
		_assault()
	else:
		_decision()
	text(("Échap : menu" if r.is_empty() else "Entrée : valider     Échap : menu") + ("     Séance avec laser" if r.get("laser", false) else ""), Vector2(120, size.y - 50), 24, MUTED)

func _rows(rows: Array) -> void:
	var y := 260.0
	for l in rows:
		text(l[0], Vector2(120, y), 30, MUTED)
		text(l[1], Vector2(620, y), 34)
		y += minf(62.0, 560.0 / rows.size())      # dix lignes tiennent au-dessus du conseil

func _precision() -> void:
	text("Précision à %d m" % int(r.range_m), Vector2(120, 150), 56)
	var pts := []
	var sum := 0
	var pulls := []
	for s in r.shots:
		pts.append(Vector2(s.x_cm, s.y_cm))
		sum += int(s.score)
		var p := Stats.pull(s.trace)
		if not is_nan(p):
			pulls.append(p)
	var g := Stats.group_stats(pts)
	pulls.sort()
	_rows([["Score", "%d / %d" % [sum, pts.size() * 10]],
		["Groupement (écart maximal)", "%.1f cm" % g.spread],
		["Rayon moyen", "%.1f cm" % g.mean_radius],
		["Décalage du groupement", "%.1f cm %s" % [absf(g.center.x), "à droite" if g.center.x > 0 else "à gauche"]],
		["", "%.1f cm %s" % [absf(g.center.y), "en bas" if g.center.y > 0 else "en haut"]],
		["Bougé 200 ms avant départ", "%.1f cm (médiane)" % pulls[pulls.size() / 2] if pulls.size() else "non mesuré"]])
	var c := Vector2(size.x * .76, size.y * .5)
	var far := 27.0
	for p in pts:
		far = maxf(far, maxf(absf(p.x), absf(p.y)) + 2)
	var px := Session.px_per_cm(size)      # l'image est étirée aux proportions de l'écran : la cible doit rester ronde
	var k := px * minf(size.y * .38 / px.y, size.x * .22 / px.x) / far
	draw_set_transform(c, 0, k)
	draw_rect(Rect2(-27, -27, 54, 54), Color("efe9da"))
	for ring in range(1, 11):
		var rad := (11 - ring) * 2.5
		draw_circle(Vector2.ZERO, rad, Color("1b1b1b") if ring >= 7 else Color("efe9da"))
		draw_arc(Vector2.ZERO, rad, 0, TAU, 96, Color("efe9da") if ring >= 7 else Color("1b1b1b"), .12, true)
	draw_set_transform(Vector2.ZERO)
	var map := func(p: Vector2): return c + p * k
	for s in r.shots:
		draw_trace(s.trace.filter(func(p): return p[0] >= -0.4 and p[0] <= 0.05), map)
	for i in pts.size():
		var q: Vector2 = map.call(pts[i])
		draw_circle(q, 11, BAD)
		text(str(i + 1), q + Vector2(-20, 6), 16, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, 40)

static func _median(a: Array) -> String:
	a.sort()
	return "%.2f s" % a[a.size() / 2] if a.size() else "aucune"

## Ce qui a arrêté la menace : l'endroit s'il a suffi, sinon les impacts au thorax qu'il fallait.
static func _cause(x: Dictionary) -> String:
	if x.how == "désarmé":
		return "bras armé"
	if x.zone == "tête" or (x.item == "couteau" and x.zone in ["bassin", "jambe"]):
		return {"tête": "tête", "bassin": "bassin", "jambe": "deux jambes"}[x.zone]
	return "%d impact%s requis" % [x.needed, "s" if x.needed > 1 else ""]

## Compte les issues et rassemble les temps, communs aux deux exercices en 3D.
func _tally() -> Dictionary:
	var d := {"n": {"touchée": 0, "manquée": 0, "erreur": 0, "correct": 0, "anticipé": 0}, "threats": 0, "fired": 0, "effective": 0,
		"extra": 0, "strays": 0, "reaction": [], "stop": [], "draw": [], "near": INF}
	for x in r.rounds:
		d.n[x.outcome] += 1
		d.threats += int(x.threat)
		d.fired += int(x.shots)
		d.strays += int(x.get("bystanders", 0))
		for s in x.shot_list:
			d.effective += int(s.zone in Personnage.EFFECTIVE)
			d.extra += int(s.get("extra", false))
		if x.outcome == "touchée":
			d.reaction.append(x.reaction_s)
			d.stop.append(x.stop_s)
			d.near = minf(d.near, x.distance_m)
		if x.get("draw_s") != null:
			d.draw.append(x.draw_s)
	return d

## Ligne de plus dans les lieux où il y a des passants.
func _strays(d: Dictionary) -> Array:
	return [["Passants touchés", str(d.strays)]] if r.rounds.any(func(x): return x.has("bystanders")) else []

const NAMES := {"arme": "Arme", "telephone": "Téléphone", "mains": "Mains levées", "couteau": "Couteau"}

func _decision() -> void:
	text("Décision", Vector2(120, 150), 56)
	var d := _tally()
	_rows([["Menaces arrêtées", "%d / %d" % [d.n["touchée"], d.threats]],
		["Il a tiré avant", str(d.n["manquée"])],
		["Tirs avant menace visible", str(d.n["anticipé"])],
		["Non hostiles épargnés", "%d / %d" % [d.n["correct"], r.rounds.size() - d.threats]],
		["Premier impact (médiane)", _median(d.reaction)],
		["Menace arrêtée (médiane)", _median(d.stop)],
		["Tirs tête ou tronc", "%d / %d" % [d.effective, d.fired]],
		["Tirs de trop", str(d.extra)]] + _strays(d))
	text("Temps mesurés depuis l'instant où l'arme devient visible.", Vector2(120, 822), 24, MUTED)
	_table({"touchée": "arrêtée", "manquée": "il a tiré", "erreur": "tir à tort", "correct": "épargné", "anticipé": "tir anticipé"})

func _assault() -> void:
	text("Attaque au couteau", Vector2(120, 150), 56)
	if r.has("level"):
		text("Niveau " + Assaut.LEVELS[r.level].name, Vector2(960, 150), 36)
		text(Decor.PLACES[r.place], Vector2(960, 196), 28, MUTED)
	var d := _tally()
	_rows([["Attaques arrêtées", "%d / %d" % [d.n["touchée"], d.threats]],
		["Contacts subis", str(d.n["manquée"])],
		["Départ le plus court réussi", "%d m" % roundi(d.near) if d.near < INF else "aucun"],
		["Non hostiles épargnés", "%d / %d" % [d.n["correct"], r.rounds.size() - d.threats]],
		["Arme en ligne (médiane)", _median(d.draw)],
		["Premier impact (médiane)", _median(d.reaction)],
		["Agresseur arrêté (médiane)", _median(d.stop)],
		["Tirs tête ou tronc", "%d / %d" % [d.effective, d.fired]],
		["Tirs de trop", str(d.extra)]] + _strays(d))
	text("Temps mesurés depuis l'instant où le couteau devient visible.", Vector2(960, 800), 24, MUTED)
	_table({"touchée": "arrêté", "manquée": "contact", "erreur": "tir à tort", "correct": "épargné", "anticipé": "tir anticipé"})
	if verdict:
		text(verdict[0], Vector2(120, 868), 30, verdict[1])

func _table(said: Dictionary) -> void:
	var y := 260.0
	for i in r.rounds.size():
		var x: Dictionary = r.rounds[i]
		var ok: bool = x.outcome in ["touchée", "correct"]
		text("%d" % (i + 1), Vector2(960, y), 26, MUTED)
		text(NAMES[x.item] + (" (hésite)" if x.hesitation else ""), Vector2(1010, y), 26)
		var what: String = "passant touché" if x.get("bystanders", 0) > 0 else ("désarmé" if x.how == "désarmé" else said[x.outcome])
		text(what, Vector2(1290, y), 26, GOOD if ok else BAD)
		if x.outcome == "touchée":
			text(_cause(x), Vector2(1450, y), 24, MUTED)
			text("%.2f s" % x.stop_s, Vector2(1670, y), 26)
		if r.mode == "assaut" and x.threat:
			text("%d m" % roundi(x.distance_m), Vector2(1780, y), 26, MUTED)
		y += 50
