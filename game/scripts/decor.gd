class_name Decor
extends Node3D
## Un lieu : ce que les exercices en attendent, quelle que soit la façon dont il est dessiné.

const PLACES := {"sous_sol": "Sous-sol", "parking": "Parking, la nuit", "ruelle": "Ruelle, la nuit", "gare": "Gare, le jour",
	"boite": "Sortie de boîte, la nuit"}
var eye := Vector3(0, 1.6, 0)
var least_fov := 0.0       # champ vertical minimal : au-dessous, la photo manque de finesse
var most_width := 110.0    # champ horizontal maximal
var night := false         # assez sombre pour une lampe torche
var crowd := {}            # réglages des passants (voir Passants) ; vide s'il n'y en a pas

static func create(place: String) -> Decor:
	return SousSol.new() if place == "sous_sol" else DecorPhoto.new(place)

## back : distance jusqu'à laquelle des personnes se tiennent ; half : demi-largeur visible à cette distance.
func build(_back: float, _half: float) -> void:
	pass

## Vrai si une personne peut se tenir là, visible en entier.
func is_free(_p: Vector3) -> bool:
	return true

## Distance du premier obstacle du décor dans une direction.
func reach(_dir: Vector3) -> float:
	return INF

## Personnages à prendre en compte pour les ombres.
func shade(_people: Array) -> void:
	pass

## Lueur d'un tir ; place : 0 pour le tireur, 1 pour l'adversaire ; energy nulle pour l'éteindre.
func glow(_place: int, _at: Vector3, _energy: float) -> void:
	pass

func light_up(_torch: Torche) -> void:
	pass

## Lumières qui battent avec la musique, à appeler à chaque image. u : 0 au creux, 1 au temps fort ; sans appel, lumière moyenne.
func pulse(_u: float) -> void:
	pass

## Trou et poussière là où une balle perdue frappe le décor.
func impact(_origin: Vector3, _dir: Vector3) -> void:
	pass

func pierce(at: Vector3, normal: Vector3, dark: Color, dust: Color) -> void:
	var p := at + normal * .014
	var h := hole(.035, dark)
	h.look_at_from_position(p, p - normal, Vector3.FORWARD if absf(normal.y) > .9 else Vector3.UP)
	add_child(h)
	puff(p, normal, dust)
	get_tree().create_timer(20.0).timeout.connect(h.queue_free)

static func hole(radius: float, color: Color) -> MeshInstance3D:
	var g := GradientTexture2D.new()
	g.width = 64
	g.height = 64
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(.5, .5)
	g.fill_to = Vector2(1, .5)
	g.gradient = Gradient.new()
	g.gradient.offsets = PackedFloat32Array([0, .45, .6, 1])
	g.gradient.colors = PackedColorArray([Color.BLACK, color, Color(color, .5), Color(color, 0)])
	var m := StandardMaterial3D.new()
	m.albedo_texture = g
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 1.0
	var q := QuadMesh.new()
	q.size = Vector2(radius * 2, radius * 2)
	var n := MeshInstance3D.new()
	n.mesh = q
	n.material_override = m
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return n

func puff(p: Vector3, normal: Vector3, color: Color) -> void:
	var c := CPUParticles3D.new()
	c.one_shot = true
	c.explosiveness = 1.0
	c.amount = 14
	c.lifetime = .45
	c.direction = normal
	c.spread = 45
	c.gravity = Vector3(0, -2, 0)
	c.initial_velocity_min = .4
	c.initial_velocity_max = 1.6
	c.scale_amount_min = .5
	c.scale_amount_max = 1.4
	var q := hole(.03, color)
	var m: StandardMaterial3D = q.material_override
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	(m.albedo_texture as GradientTexture2D).gradient.colors = PackedColorArray([Color(color, .7), Color(color, .5), Color(color, .25), Color(color, 0)])
	c.mesh = q.mesh
	c.material_override = m
	q.free()
	c.position = p
	add_child(c)
	c.emitting = true
	c.finished.connect(c.queue_free)
