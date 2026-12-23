extends ScreenBase
## Bilan de la dernière séance.

var r := {}

func _ready() -> void:
	r = Session.last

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
	text("Échap : menu" + ("     Séance avec laser" if r.get("laser", false) else ""), Vector2(120, size.y - 50), 24, MUTED)

func _rows(rows: Array) -> void:
	var y := 260.0
	for l in rows:
		text(l[0], Vector2(120, y), 30, MUTED)
		text(l[1], Vector2(620, y), 34)
		y += 62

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
	var k := size.y * .38 / far
	draw_set_transform(c, 0, Vector2(k, k))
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
		["Tirs tête ou torse", "%d / %d" % [d.effective, d.fired]],
		["Tirs de trop", str(d.extra)]] + _strays(d))
	text("Temps mesurés depuis l'instant où l'arme devient visible.", Vector2(120, 822), 24, MUTED)
	_table({"touchée": "arrêtée", "manquée": "il a tiré", "erreur": "tir à tort", "correct": "épargné", "anticipé": "tir anticipé"})

func _assault() -> void:
	text("Attaque au couteau", Vector2(120, 150), 56)
	var d := _tally()
	_rows([["Attaques arrêtées", "%d / %d" % [d.n["touchée"], d.threats]],
		["Contact subi", str(d.n["manquée"])],
		["Départ le plus court réussi", "%d m" % roundi(d.near) if d.near < INF else "aucun"],
		["Non hostiles épargnés", "%d / %d" % [d.n["correct"], r.rounds.size() - d.threats]],
		["Arme en ligne (médiane)", _median(d.draw)],
		["Premier impact (médiane)", _median(d.reaction)],
		["Agresseur arrêté (médiane)", _median(d.stop)],
		["Tirs tête ou torse", "%d / %d" % [d.effective, d.fired]],
		["Tirs de trop", str(d.extra)]] + _strays(d))
	text("Temps mesurés depuis l'instant où le couteau devient visible.", Vector2(120, 884), 24, MUTED)
	_table({"touchée": "arrêté", "manquée": "contact", "erreur": "tir à tort", "correct": "épargné", "anticipé": "tir anticipé"})

func _table(said: Dictionary) -> void:
	var y := 260.0
	for i in r.rounds.size():
		var x: Dictionary = r.rounds[i]
		var ok: bool = x.outcome in ["touchée", "correct"]
		text("%d" % (i + 1), Vector2(960, y), 26, MUTED)
		text(NAMES[x.item] + (" (hésite)" if x.hesitation else ""), Vector2(1010, y), 26)
		text("passant touché" if x.get("bystanders", 0) > 0 else said[x.outcome], Vector2(1290, y), 26, GOOD if ok else BAD)
		if x.outcome == "touchée":
			text("%d impact%s requis" % [x.needed, "s" if x.needed > 1 else ""] if x.zone != "tête" else "tête", Vector2(1450, y), 24, MUTED)
			text("%.2f s" % x.stop_s, Vector2(1670, y), 26)
		if r.mode == "assaut" and x.threat:
			text("%d m" % roundi(x.distance_m), Vector2(1780, y), 26, MUTED)
		y += 50
