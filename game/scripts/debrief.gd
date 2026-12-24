extends ScreenBase
## Bilan de la dernière séance, puis la suite : recommencer, ou changer de niveau s'il y en a.

## Exercices à niveaux : les niveaux, ce que l'on compte, et combien il en faut pour passer au suivant selon le nombre de menaces.
const LADDERS := {"assaut": {"levels": Assaut.LEVELS, "one": "%d attaque arrêtée sur %d", "many": "%d attaques arrêtées sur %d", "miss": 2},
	"immersion": {"levels": Immersion.LEVELS, "one": "%d menace arrêtée à temps sur %d", "many": "%d menaces arrêtées à temps sur %d", "miss": 1},
	"hall": {"levels": Hall.LEVELS, "one": "%d menace arrêtée à temps sur %d", "many": "%d menaces arrêtées à temps sur %d", "miss": 1}}
const SHUT := 1.0          # s, boutons inactifs : à la souris, un dernier tir ne doit pas les déclencher
var r := {}
var verdict := []          # ce que la séance donne pour le niveau : phrase et couleur

func _ready() -> void:
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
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

## Conseille le niveau suivant si presque toutes les menaces ont été arrêtées sans tir à tort, le précédent si moins de 2 l'ont été.
func _judge(row: HBoxContainer) -> void:
	var ladder: Dictionary = LADDERS[r.mode]
	var levels: Dictionary = ladder.levels
	var names: Array = levels.keys()
	var i := names.find(r.level)
	var d := _tally()
	var stopped: int = d.n["touchée"]
	var enough: int = d.threats - ladder.miss
	var said: String = ladder["many" if stopped > 1 else "one"] % [stopped, d.threats]
	if stopped >= enough and d.n["erreur"] + d.strays == 0:
		if i + 1 < names.size():
			var up: String = levels[names[i + 1]].name
			verdict = [said + ", sans tir à tort : passez au niveau " + up, ACCENT]
			_action(row, "Niveau suivant : " + up, names[i + 1])
		else:
			verdict = [said + ", sans tir à tort : niveau %s réussi" % levels[r.level].name, GOOD]
	elif stopped < 2 and i > 0:
		var down: String = levels[names[i - 1]].name
		verdict = ["%s : le niveau %s laisse plus de temps pour réagir" % [said, down], ACCENT]
		_action(row, "Niveau précédent : " + down, names[i - 1])
	else:
		verdict = ["Objectif : " + ladder.many % [enough, d.threats] + ", sans tir à tort", MUTED]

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
	behind(r.mode if r.get("mode", "") in Menu_.EXERCISES else "", .06)
	if r.is_empty():
		centered("Aucune séance à afficher", size.y * .5)
	elif r.mode == "precision":
		_precision()
	elif r.mode == "assaut":
		_assault()
	elif r.mode in ["immersion", "hall"]:
		_watch()
	elif r.mode == "abri":
		_cover()
	elif r.mode == "survie":
		_survival()
	elif r.mode == "chrono":
		_timed()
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
	title("Précision à %d m" % int(r.range_m), Vector2(120, 150))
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
		["Groupement (écart maximal)", num(g.spread, 1) + " cm"],
		["Rayon moyen", num(g.mean_radius, 1) + " cm"],
		["Décalage du groupement", "%s cm %s" % [num(absf(g.center.x), 1), "à droite" if g.center.x > 0 else "à gauche"]],
		["", "%s cm %s" % [num(absf(g.center.y), 1), "en bas" if g.center.y > 0 else "en haut"]],
		["Bougé 200 ms avant départ", "%s cm (médiane)" % num(pulls[pulls.size() / 2], 1) if pulls.size() else "non mesuré"]])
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
	a = a.filter(func(x): return x != null)      # une menace très lointaine n'a pas de temps de réaction
	a.sort()
	return num(a[a.size() / 2]) + " s" if a.size() else "aucune"

## Ce qui a arrêté la menace : l'endroit s'il a suffi, sinon les impacts au thorax qu'il fallait.
static func _cause(x: Dictionary) -> String:
	if x.how == "désarmé":
		return "bras armé"
	if x.zone == "tête" or (x.item == "couteau" and x.zone in ["bassin", "jambe"]):
		return {"tête": "tête", "bassin": "bassin", "jambe": "deux jambes"}[x.zone]
	return "%d impact%s requis" % [x.needed, "s" if x.needed > 1 else ""]

## Compte les issues et rassemble les temps, communs aux exercices en 3D.
func _tally() -> Dictionary:
	var d := {"n": {"touchée": 0, "manquée": 0, "erreur": 0, "correct": 0, "anticipé": 0, "tardive": 0, "échappée": 0, "pour rien": 0, "rendu": 0}, "threats": 0, "fired": 0, "effective": 0,
		"extra": 0, "strays": 0, "reaction": [], "stop": [], "draw": [], "near": INF}
	for x in r.rounds:
		d.n[x.outcome] += 1
		d.threats += int(x.threat and x.outcome != "rendu")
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
	title("Décision", Vector2(120, 150))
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
	title("Attaque au couteau", Vector2(120, 150))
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
			text(num(x.stop_s) + " s", Vector2(1670, y), 26)
		if r.mode == "assaut" and x.threat:
			text("%d m" % roundi(x.distance_m), Vector2(1780, y), 26, MUTED)
		y += 50

## Somme d'une même valeur sur toute la séance.
func _sum(key: String) -> int:
	return r.rounds.reduce(func(a, x): return a + int(x.get(key, 0)), 0)

## Mode immersif et Hall : la chronologie de la ronde ou des situations.
func _watch() -> void:
	title("Mode immersif" if r.mode == "immersion" else {"otage": "Hall : prise d'otage", "melange": "Hall : panique et otages"}.get(r.get("kind"), "Hall"), Vector2(120, 150))
	if r.has("level"):
		text(("" if r.mode == "hall" else Decor.PLACES[r.place] + ", ") + "niveau " + LADDERS[r.mode].levels[r.level].name, Vector2(900, 150), 36)
	var d := _tally()
	var given: Array = r.rounds.filter(func(x): return x.outcome == "rendu")
	var calm: int = r.rounds.size() - d.threats - given.size()
	var margins: Array = r.rounds.filter(func(x): return x.get("margin_cm") != null and not x.captive_hit).map(func(x): return x.margin_cm)
	var first: Array = r.rounds.filter(func(x): return x.get("priority", "") != "")
	_rows([["Menaces arrêtées à temps", "%d / %d" % [d.n["touchée"], d.threats]],
		["Arrêtées trop tard", str(d.n["tardive"])],
		["Jamais arrêtées", str(d.n["échappée"])],
		["Sans danger, bien jugées", "%d / %d" % [d.n["correct"], calm]] if calm else [],
		["Redditions respectées", "%d / %d" % [given.filter(func(x): return not x.after_surrender).size(), given.size()]] if given else [],
		["Fusil arrêté avant le preneur d'otage", "%d / %d" % [first.filter(func(x): return x.priority == "bonne").size(), first.size()]] if first else [],
		["Balle la plus proche de l'otage", num(margins.min(), 0) + " cm"] if margins else [],
		["Innocents touchés par vous", str(d.strays - given.filter(func(x): return x.after_surrender).size())],
		["Victimes des agresseurs", str(_sum("victims"))] if r.get("kind") != "otage" else [],
		["Coups reçus", str(_sum("taken"))],
		["Premier impact (médiane)", _median(d.reaction)],
		["Menace arrêtée (médiane)", _median(d.stop)],
		["Tirs tête ou tronc", "%d / %d" % [d.effective, d.fired]],
		["Tirs de trop ou sans menace", str(d.extra + _sum("stray") + d.n["anticipé"])]].filter(func(l): return l != []))
	var y := 250.0
	for x in r.rounds:
		var said: Array = {"touchée": ["arrêté", GOOD], "tardive": ["arrêté trop tard", ACCENT], "échappée": ["jamais arrêté", BAD], "anticipé": ["tir anticipé", BAD],
			"erreur": ["tir à tort", BAD], "pour rien": ["tir inutile", ACCENT], "correct": ["bien jugé", GOOD], "rendu": ["bien jugé", GOOD]}[x.outcome]
		if x.bystanders > 0:
			said = ["rendu, abattu" if x.get("after_surrender") else ("otage touché" if x.get("captive_hit") else ("innocent touché" if x.threat else said[0])), BAD]
		text(x.clock, Vector2(900, y), 24, MUTED)
		text(x.event, Vector2(1010, y), 26)
		text(said[0], Vector2(1400, y), 26, said[1])
		text(_told(x), Vector2(1640, y), 24, MUTED)
		y += 48
	text("Temps mesurés depuis que l'arme est visible" + (", ou que l'agresseur se découvre." if r.get("kind", "foule") != "foule" else "."), Vector2(900, 824), 22, MUTED)
	if verdict:
		text(verdict[0], Vector2(120, 868), 30, verdict[1])

## Ce qui s'est passé, en quelques mots.
static func _told(x: Dictionary) -> String:
	var r := []
	if x.outcome == "touchée" and x.stop_s != null:
		r.append(num(x.stop_s) + " s")
	if x.get("margin_cm") != null and x.bystanders == 0:
		r.append("à %s cm" % num(x.margin_cm, 0))
	if x.get("yielding", false):
		r.append("il se rendait")
	if x.taken > 0:
		r.append("%d reçu%s" % [x.taken, "s" if x.taken > 1 else ""])
	if x.victims > 0:
		r.append("%d victime%s" % [x.victims, "s" if x.victims > 1 else ""])
	return ", ".join(PackedStringArray(r))

## Tir chronométré : chaque passage, et tous les impacts sur la même cible.
func _timed() -> void:
	var walled: bool = r.get("obstacle", false)
	title("Tir chronométré à %d m" % int(r.range_m) + (", derrière la barricade" if walled else ""), Vector2(120, 150))
	var first := []
	var splits := []
	var reloads := []
	var best := 0.0
	var zones := {"A": 0, "C": 0, "D": 0, "": 0, "?": 0}
	for p in r.passes:
		first.append(p.first_s)
		reloads.append(p.reload_s)
		best = maxf(best, p.factor)
		for i in p.shots.size():
			zones[p.shots[i].zone] += 1
			if i > 0 and i not in p.loads.map(func(n): return int(n)):
				splits.append(p.shots[i].t - p.shots[i - 1].t)
	var quick: Array = first.filter(func(x): return x != null)
	var sum := func(key: String) -> int: return r.passes.reduce(func(a, p): return a + int(p[key]), 0)
	var by_stance := []
	for s in Barricade.STANCES if walled else []:
		by_stance.append(["Premier tir, " + s.to_lower(), _median(r.passes.filter(func(p): return Barricade.PORTS[p.port].stance == s).map(func(p): return p.first_s))])
	_rows([["Passages sans faute", "%d / %d" % [r.passes.filter(func(p): return p.faults.is_empty()).size(), r.passes.size()]],
		["Premier tir (médiane)", _median(first)],
		] + by_stance + [["Premier tir, le plus rapide", num(quick.min()) + " s" if quick else "aucun"],
		["Entre deux tirs (médiane)", _median(splits)],
		["Points", "%d / %d" % [sum.call("points"), sum.call("most")]],
		["Impacts A, C, D", "%d, %d, %d" % [zones.A, zones.C, zones.D]],
		["Manqués", str(zones[""])],
		["Meilleur facteur", num(best)],
		["Faux départs", str(sum.call("false_starts"))]] + ([["Rechargement (médiane)", _median(reloads)]] if r.counted else [])
		+ ([["Tirs non vus par la caméra", str(zones["?"])]] if zones["?"] else []))
	for c in [["Consigne", 880, 0], ["1er tir", 1200, 1], ["Temps", 1300, 1], ["Points", 1400, 1], ["Facteur", 1510, 1]]:
		text(c[0], Vector2(c[1], 212), 24, MUTED, HORIZONTAL_ALIGNMENT_RIGHT if c[2] else HORIZONTAL_ALIGNMENT_LEFT, 100 if c[2] else -1)
	var y := 256.0
	for i in r.passes.size():
		var p: Dictionary = r.passes[i]
		text(str(i + 1), Vector2(800, y), 26, MUTED, HORIZONTAL_ALIGNMENT_RIGHT, 50)
		text(Chrono.ORDERS[p.order].name, Vector2(880, y), 26, INK if p.faults.is_empty() else BAD)
		for c in [[num(p.first_s) if p.first_s != null else "aucun", 1200], [num(p.total_s) if p.total_s != null else "", 1300],
				["%d / %d" % [p.points, p.most], 1400], [num(p.factor), 1510]]:
			text(c[0], Vector2(c[1], y), 26, GOOD if p.record and c[1] == 1510 else INK, HORIZONTAL_ALIGNMENT_RIGHT, 100)
		y += minf(48.0, 600.0 / r.passes.size())
	var k := .34
	var at := Vector2(1640, 190)
	Cible.draw_flat(self, at, k)
	for p in r.passes:
		for s in p.shots:
			if s.x != null:
				draw_circle((at + Vector2(s.x, s.y) * k).clamp(at - Vector2(16, 16), at + Cible.SIZE * k + Vector2(16, 16)), 5.5, BAD, true, -1.0, true)
	text("Facteur : points divisés par le temps. À 7 m, un premier tir en 1,75 s est dans la moyenne ; 1 s est le fait d'un tireur confirmé.",
		Vector2(120, 868), 24, MUTED)

## Abri : ce qu'a coûté chaque adversaire en temps passé à découvert.
func _cover() -> void:
	title("Abri", Vector2(120, 150))
	var d := _tally()
	var bare: float = r.rounds.reduce(func(a, x): return a + x.exposed, 0.0)
	var trips := _sum("trips")
	var left: int = r.rounds.reduce(func(a, x): return a + int(x.sides[0]), 0)
	var hit: int = r.rounds.reduce(func(a, x): return a + x.shot_list.filter(func(s): return s.zone != "à côté").size(), 0)
	_rows([["Adversaires arrêtés à temps", "%d / %d" % [d.n["touchée"], r.rounds.size()]],
		["Arrêtés après vous avoir touché", str(d.n["tardive"])],
		["Coups reçus", str(_sum("taken"))],
		["Temps à découvert", num(bare, 1) + " s"],
		["Sorties à gauche, à droite", "%d, %d" % [left, trips - left]],
		["Durée d'une sortie (moyenne)", num(bare / trips, 1) + " s" if trips else "aucune"],
		["Premier impact (médiane)", _median(d.reaction)],
		["Adversaire arrêté (médiane)", _median(d.stop)],
		["Tirs au but", "%d / %d" % [hit, d.fired + _sum("own")]],
		["Dont tirs dans votre abri", str(_sum("own"))]])
	for c in [["Issue", 1040, 0], ["À découvert", 1290, 1], ["Sorties", 1430, 1], ["Reçus", 1550, 1], ["Arrêté en", 1700, 1]]:
		text(c[0], Vector2(c[1], 212), 24, MUTED, HORIZONTAL_ALIGNMENT_RIGHT if c[2] else HORIZONTAL_ALIGNMENT_LEFT, 140 if c[2] else -1)
	var y := 262.0
	for i in r.rounds.size():
		var x: Dictionary = r.rounds[i]
		var said: Array = {"touchée": ["arrêté", GOOD], "tardive": ["arrêté trop tard", ACCENT], "anticipé": ["tir anticipé", BAD]}.get(x.outcome, ["jamais arrêté", BAD])
		text(str(i + 1), Vector2(980, y), 26, MUTED)
		text(said[0], Vector2(1040, y), 26, said[1])
		for c in [[num(x.exposed, 1) + " s", 1290, INK], [str(int(x.trips)), 1430, INK], [str(int(x.taken)), 1550, BAD if x.taken > 0 else MUTED],
				[num(x.stop_s) + " s" if x.stop_s != null else "", 1700, INK]]:
			text(c[0], Vector2(c[1], y), 26, c[2], HORIZONTAL_ALIGNMENT_RIGHT, 140)
		y += 56
	text("À découvert : l'adversaire, sorti de sa cachette, vous verrait. Temps de tir mesurés depuis l'instant où son arme devient visible.",
		Vector2(120, 868), 24, MUTED)

func _survival() -> void:
	title("Survie", Vector2(120, 150))
	text("%s points" % Survie.spaced(int(r.score)), Vector2(120, 262), 84, ACCENT)
	text("Nouveau record" if r.beaten else "Record : %s" % Survie.spaced(int(r.record)), Vector2(120, 316), 30, GOOD if r.beaten else MUTED)
	var d := _tally()
	var said := [["Vague atteinte", str(r.waves.size())],
		["Agresseurs arrêtés", str(r.rounds.size())],
		["Dont d'un tir à la tête", str(r.rounds.filter(func(x): return x.zone == "tête").size())],
		["Meilleure série", str(int(r.chain))],
		["Premier impact (médiane)", _median(d.reaction)],
		["Tirs au but", "%d / %d" % [r.landed, r.fired]],
		["Civils touchés par vous", str(int(r.hurt))],
		["Coups reçus", str(int(r.taken))],
		["Durée", "%d min %02d" % [int(r.duration_s) / 60, int(r.duration_s) % 60]]]
	var y := 390.0
	for l in said:
		text(l[0], Vector2(120, y), 30, MUTED)
		text(l[1], Vector2(620, y), 34)
		y += 54
	for c in [["Vague", 960, HORIZONTAL_ALIGNMENT_LEFT], ["Arrêtés", 1080, HORIZONTAL_ALIGNMENT_RIGHT], ["Reçus", 1250, HORIZONTAL_ALIGNMENT_RIGHT],
			["Civils", 1420, HORIZONTAL_ALIGNMENT_RIGHT], ["Points", 1600, HORIZONTAL_ALIGNMENT_RIGHT]]:
		text(c[0], Vector2(c[1], 262), 24, MUTED, c[2], 150)
	y = 312.0
	for w in r.waves.slice(-11):      # les dernières, si la partie a été longue
		text(str(int(w.wave)), Vector2(960, y), 28)
		text("%d / %d" % [w.stopped, w.foes], Vector2(1080, y), 28, GOOD if w.stopped == w.foes else INK, HORIZONTAL_ALIGNMENT_RIGHT, 150)
		text(str(int(w.taken)), Vector2(1250, y), 28, BAD if w.taken > 0 else MUTED, HORIZONTAL_ALIGNMENT_RIGHT, 150)
		text(str(int(w.hurt)), Vector2(1420, y), 28, BAD if w.hurt > 0 else MUTED, HORIZONTAL_ALIGNMENT_RIGHT, 150)
		text(Survie.spaced(int(w.score)), Vector2(1600, y), 28, INK, HORIZONTAL_ALIGNMENT_RIGHT, 150)
		y += 46
