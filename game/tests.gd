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
	quit(0)
