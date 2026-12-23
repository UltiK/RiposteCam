class_name Stats
extends RefCounted
## Calculs de tir, sans dépendance au reste du jeu.

## Anneaux de 2,5 cm : 10 au centre, 0 hors de la cible de 50 cm.
static func score_of(cm: Vector2) -> int:
	return clampi(10 - int(floor(cm.length() / 2.5)), 0, 10)

static func group_stats(pts: Array) -> Dictionary:
	var c := Vector2.ZERO
	for p in pts:
		c += p
	c /= pts.size()
	var spread := 0.0
	var mean := 0.0
	for a in pts:
		mean += a.distance_to(c) / pts.size()
		for b in pts:
			spread = maxf(spread, a.distance_to(b))
	return {"center": c, "spread": spread, "mean_radius": mean}

## Déplacement de la visée (cm) pendant les 200 ms qui précèdent le départ du coup.
static func pull(trace: Array) -> float:
	var before = null
	var at = null
	for p in trace:
		if p[0] <= -0.2:
			before = Vector2(p[1], p[2])
		if p[0] <= 0.0:
			at = Vector2(p[1], p[2])
	return before.distance_to(at) if before != null and at != null else NAN
