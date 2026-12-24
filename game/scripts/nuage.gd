class_name Nuage
extends MeshInstance3D
## Bouffée brève dans la scène : poussière d'un mur, brume et gouttelettes à l'impact, flamme et fumée d'une arme.

## Gardés en mémoire : recompilés à chaque usage, ils figeraient l'image au moment du tir.
const EFFECTS := {"nuage": preload("res://scripts/nuage.gdshader"), "flamme_3d": preload("res://scripts/flamme_3d.gdshader")}
var _born := Tracker.now()
var _life := 0.4
var _mat := ShaderMaterial.new()

## size : demi-largeur finale, en m ; life : durée, en s.
func _init(at: Vector3, color: Color, size: float, life: float, drops := 0, effect := "nuage") -> void:
	_life = life
	top_level = true
	position = at
	var q := QuadMesh.new()
	q.size = Vector2(size, size) * 2.0
	mesh = q
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	_mat.shader = EFFECTS[effect]
	_mat.set_shader_parameter("seed", randf() * 50.0)
	if effect == "nuage":
		_mat.set_shader_parameter("color", color)
		_mat.set_shader_parameter("drops", drops)
	material_override = _mat

## Coup de feu d'un adversaire : flamme à la bouche de son arme, puis un peu de fumée. toward : vers le tireur.
static func shot(parent: Node, muzzle: Vector3, toward: Vector3) -> void:
	parent.add_child(Nuage.new(muzzle + toward * .06, Color.WHITE, .30, .08, 0, "flamme_3d"))
	parent.add_child(Nuage.new(muzzle + toward * .10 + Vector3(0, .05, 0), Color(.75, .74, .72, .35), .30, .9))

## Dessine une fois chaque effet et les objets donnés, trop petits pour se voir : au premier vrai tir, l'image ne se figera pas.
static func warm(parent: Node, at: Vector3, objects: Array) -> void:
	for effect in EFFECTS:
		parent.add_child(Nuage.new(at, Color(1, 1, 1, .01), .001, .3, 1, effect))
	for o: Node3D in objects:
		parent.add_child(o)
		o.position = at
		o.scale = Vector3.ONE * .001
		parent.get_tree().create_timer(.3).timeout.connect(o.hide)      # cachés, pas supprimés : leur matière reste prête

func _process(_d: float) -> void:
	var age := (Tracker.now() - _born) / _life
	if age >= 1.0:
		queue_free()
	_mat.set_shader_parameter("age", clampf(age, 0.0, 1.0))
