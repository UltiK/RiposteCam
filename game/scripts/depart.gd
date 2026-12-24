class_name Depart
extends Control
## Départ du coup, par-dessus les exercices : une flamme brève là où l'arme vise, puis un peu de fumée qui monte.
## La flamme part dès l'annonce du tir, sans attendre l'impact. Vue du tireur, elle déborde autour du guidon de la vraie arme.

const EFFECTS := {"flamme": preload("res://scripts/flamme.gdshader"), "fumee": preload("res://scripts/fumee.gdshader")}
const FLAME := 0.075       # s
const SMOKE := 1.1
const KEPT := 5            # fumées affichées en même temps, au plus
const SHADE := {"ruelle": .50, "parking": .42, "boite": .48, "sous_sol": .78, "gare": .92, "hall": .88, "precision": .75, "stand": .8}      # clarté de la fumée selon le lieu
var active := false        # vrai seulement pendant un exercice
var shade := .6
var _live: Array = []      # [image, début, durée]

func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	z_index = 90
	Tracker.bang.connect(_go)

func start(place: String, on_exercise: bool) -> void:
	active = on_exercise
	shade = SHADE.get(place, .5)
	for x in _live:
		x[0].queue_free()
	_live.clear()
	if on_exercise:
		for kind in EFFECTS:      # dessinés une fois, d'un pixel : le premier tir n'attendra pas la carte graphique
			_add(kind, Vector2(2, 2), Vector2(1, 1), .3)

func _go() -> void:
	if not active:
		return
	var at := Tracker.aim.clamp(Vector2(.02, .02), Vector2(.98, .98)) * size
	var px := Session.px_per_cm(size)
	# La bouche est à bout de bras : la flamme couvre quelques degrés, sans remplir un petit écran.
	var r := minf(.055 * Session.distance_cm, .24 * Session.screen_h_cm())
	at.y += .12 * r * px.y      # le canon est sous la ligne de visée
	if _live.size() >= 2 * KEPT:
		for i in 2:
			_live.pop_front()[0].queue_free()
	_add("fumee", at - Vector2(0, .4) * r * px * 2.2, r * px * 2.2, SMOKE)      # elle naît à la bouche et monte
	_add("flamme", at, r * px * 1.35, FLAME)

func _add(kind: String, at: Vector2, half: Vector2, life: float) -> void:
	var m := ShaderMaterial.new()
	m.shader = EFFECTS[kind]
	m.set_shader_parameter("seed", randf() * 50.0)
	if kind == "fumee":
		m.set_shader_parameter("shade", shade)
	var c := ColorRect.new()
	c.mouse_filter = MOUSE_FILTER_IGNORE
	c.material = m
	c.position = at - half
	c.size = half * 2.0
	add_child(c)
	_live.append([c, Tracker.now(), life])

func _process(_d: float) -> void:
	for x in _live.duplicate():
		var age: float = (Tracker.now() - x[1]) / x[2]
		if age >= 1.0:
			x[0].queue_free()
			_live.erase(x)
		else:
			(x[0].material as ShaderMaterial).set_shader_parameter("age", maxf(age, 0.0))
