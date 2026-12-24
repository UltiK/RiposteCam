extends SceneTree
## godot --headless --path game --script tests.gd

func check(ok: bool, what: String) -> void:
	print(("ok      " if ok else "ECHEC   ") + what)
	if not ok:
		quit(1)

func _init() -> void:
	var D = load("res://scripts/stats.gd")
	check(D.score_of(Vector2.ZERO) == 10 and D.score_of(Vector2(2.6, 0)) == 9 and D.score_of(Vector2(30, 0)) == 0, "score par anneau")
	var g: Dictionary = D.group_stats([Vector2(0, 0), Vector2(4, 0), Vector2(0, 3), Vector2(4, 3)])
	check(is_equal_approx(g.spread, 5.0) and g.center.is_equal_approx(Vector2(2, 1.5)) and is_equal_approx(g.mean_radius, 2.5), "statistiques de groupement")
	check(is_equal_approx(D.pull([[-.3, 0, 0], [-.21, 1, 0], [-.1, 2, 0], [0.0, 4, 4], [.1, 9, 9]]), 5.0), "bougé avant départ")
	check(is_nan(D.pull([])), "trace vide")
	var T = load("res://scripts/cible.gd")
	var at := func(x: float, y: float) -> String: return T.told(T.judge(Vector2(x, y)))
	check(at.call(360, 96) == "tête, A" and at.call(360, 200) == "tête, C" and at.call(360, 550) == "torse, A" and at.call(170, 550) == "torse, C"
		and at.call(60, 550) == "torse, D", "zones de la cible IPSC")
	check(at.call(238.5, 550) == "torse, A" and at.call(237, 550) == "torse, C" and at.call(5.5, 550) == "torse, D" and at.call(3, 550) == "manqué"
		and at.call(150, 100) == "manqué", "la ligne touchée donne la meilleure zone, le bord ne vaut rien")
	var shots := func(zones: Array) -> Array: return zones.map(func(z): return {"part": z[0], "zone": z[1]})
	var order := {"parts": {"tête": 2, "torse": 2}}
	var m: Dictionary = T.mark(order, shots.call([["tête", "A"], ["tête", "C"], ["torse", "A"], ["torse", "D"]]), [])
	check(m.points == 14 and m.most == 20 and m.faults.is_empty(), "note : 5 + 3 + 5 + 1")
	m = T.mark(order, shots.call([["tête", "A"], ["torse", "A"], ["torse", "A"], ["torse", "D"]]), [])
	check(m.points == 5 and m.faults == ["1 tête sur 2"], "une tête manque : meilleurs impacts gardés, dix points de moins")
	m = T.mark(order, shots.call([["tête", "A"], ["tête", "A"], ["torse", "A"], ["torse", "A"], ["torse", "A"]]), [])
	check(m.points == 10 and m.faults == ["1 tir de trop"], "tir de trop : dix points de moins")
	m = T.mark(order, shots.call([["", "?"], ["tête", "A"], ["torse", "A"], ["torse", "A"]]), [])
	check(m.points == 15 and m.faults.is_empty() and m.unseen == 1, "tir non vu : ni gagné ni perdu")
	m = T.mark({"parts": {"torse": 4}, "reload": 2}, shots.call([["torse", "A"], ["torse", "A"], ["torse", "A"], ["torse", "A"]]), [3])
	check(m.points == 10 and m.faults == ["rechargement oublié"], "rechargé trop tard : rechargement oublié")
	var B = load("res://scripts/barricade.gd")
	var seen := true
	var hidden := true
	for far in [5.0, 7.0, 10.0, 15.0, 25.0]:
		for spot in [Vector2(-.18, 1.66), Vector2(.18, 1.66), Vector2(0, 1.76), Vector2(-.22, 1.1), Vector2(.22, 1.1), Vector2(0, 1.4)]:      # bords de la cible
			for port in B.PORTS:
				var head: Vector2 = B.stand_at(port, far, spot.y)
				var from := Vector2(head.x, B.EYE - head.y)
				var at_: Vector2 = from.lerp(Vector2(0, spot.y), B.FAR / far) + Vector2(B.REST, 0)
				seen = seen and B.through(at_) == port
			hidden = hidden and B.through(Vector2(0, B.EYE).lerp(spot, B.FAR / far) + Vector2(B.REST, 0)) == "bois"
	check(seen, "barricade : chaque ouverture montre la cible à toutes les distances")
	check(hidden, "barricade : droit, on est à couvert")
	check(B.through(Vector2(.05, .05)) == "bois" and B.through(Vector2(.3, .1)) == "côté" and B.through(Vector2(-.1, 1)) == "côté", "barricade : bois, encoche et côté")
	check(is_equal_approx(B.sunk(.05, .4), .05) and is_equal_approx(B.sunk(.4, .4), B.DOWN) and is_equal_approx(B.sunk(.9, 1.0), .9), "barricade : la vue descend jusqu'en bas, même accroupi à moitié")
	var by := func(ways: Array) -> Array: return ways.map(func(v): return {"part": "" if v == "bois" else "torse", "zone": "" if v == "bois" else "A", "via": v})
	order = {"parts": {"torse": 2}, "port": "carre_haut"}
	m = T.mark(order, by.call(["carre_haut", "carre_haut"]), [])
	check(m.points == 10 and m.faults.is_empty(), "barricade : par la bonne ouverture")
	m = T.mark({"parts": {"torse": 4}, "port": "carre_haut"}, by.call(["carre_haut", "carre_haut", "côté", "fente"]), [])
	check(m.points == 10 and m.faults == ["autre ouverture"], "barricade : une autre ouverture coûte dix points, une fois")
	m = T.mark({"parts": {"torse": 4}, "port": "carre_haut"}, by.call(["carre_haut", "carre_haut", "carre_haut", "bois"]), [])
	check(m.points == 5 and m.faults == ["3 torse sur 4"], "barricade : un tir dans le bois est un impact manquant")
	var calm = load("res://scripts/lissage.gd").new()
	var luck := RandomNumberGenerator.new()
	luck.seed = 2
	var still := []
	var late := 0.0
	var slow := 0.0
	for i in 300:      # immobile 5 s, puis 40 cm en une demi-seconde, puis 5 cm en une seconde ; mesures à 30 Hz, justes à 4 mm près
		var t := i / 30.0
		var real := .4 * clampf((t - 5.0) / .5, 0.0, 1.0) + .05 * clampf(t - 7.0, 0.0, 1.0)
		calm.add(Vector2(real + luck.randfn(0, .004), luck.randfn(0, .004)), t)
		if t > 1.0 and t < 5.0:
			still.append(calm.at.x)
		elif t >= 5.0 and t < 6.0:
			late = maxf(late, absf(calm.at.x - real))
		elif t >= 7.0 and t < 8.5:
			slow = maxf(slow, absf(calm.at.x - real))
	var hop := 0.0
	for i in range(1, still.size()):
		hop = maxf(hop, absf(still[i] - still[i - 1]))
	print("        saut %.1f mm au plus, retard %.0f mm en mouvement rapide, %.0f mm en mouvement lent" % [hop * 1000, late * 1000, slow * 1000])
	check(hop < .0025 and still.max() - still.min() < .012, "lissage : la vue ne tremble pas quand la tête est immobile")
	check(late < .08 and slow < .03, "lissage : elle suit un mouvement, rapide ou lent")
	quit(0)
