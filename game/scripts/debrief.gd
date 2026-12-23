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
	else:
		_decision()
	text("Échap : menu", Vector2(120, size.y - 50), 24, MUTED)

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

func _decision() -> void:
	text("Décision", Vector2(120, 150), 56)
	var n := {"touchée": 0, "manquée": 0, "erreur": 0, "correct": 0, "anticipé": 0}
	var times := []
	var threats := 0
	var fired := 0
	var effective := 0
	for x in r.rounds:
		n[x.outcome] += 1
		threats += int(x.threat)
		fired += int(x.shots)
		for s in x.get("shot_list", []):
			effective += int(s.zone in Personnage.EFFECTIVE)
		if x.outcome == "touchée":
			times.append(x.reaction_s)
	times.sort()
	_rows([["Menaces neutralisées", "%d / %d" % [n["touchée"], threats]],
		["Il a tiré le premier", str(n["manquée"])],
		["Tirs avant menace visible", str(n["anticipé"])],
		["Non hostiles épargnés", "%d / %d" % [n["correct"], r.rounds.size() - threats]],
		["Réaction médiane", "%.2f s" % times[times.size() / 2] if times.size() else "aucune"],
		["Plus rapide", "%.2f s" % times[0] if times.size() else "aucune"],
		["Tirs tête ou torse", "%d / %d" % [effective, fired]]])
	text("Réaction mesurée depuis l'instant où l'arme devient visible.", Vector2(120, 740), 24, MUTED)
	var names := {"arme": "Arme", "telephone": "Téléphone", "mains": "Mains levées"}
	var said := {"touchée": "neutralisée", "manquée": "il a tiré", "erreur": "tir à tort", "correct": "épargné", "anticipé": "tir anticipé"}
	var y := 260.0
	for i in r.rounds.size():
		var x: Dictionary = r.rounds[i]
		var ok: bool = x.outcome in ["touchée", "correct"]
		text("%d" % (i + 1), Vector2(960, y), 26, MUTED)
		text(names[x.item] + (" (hésite)" if x.hesitation else ""), Vector2(1010, y), 26)
		text(said[x.outcome], Vector2(1330, y), 26, GOOD if ok else BAD)
		if x.zone != null:
			text(x.zone, Vector2(1530, y), 26)
		if x.reaction_s != null:
			text("%.2f s" % x.reaction_s, Vector2(1650, y), 26)
		y += 50
