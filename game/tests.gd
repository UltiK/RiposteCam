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
	quit(0)
