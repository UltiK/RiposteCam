class_name Decor
extends Node3D
## Un lieu : ce que les exercices en attendent, quelle que soit la façon dont il est dessiné.

const PLACES := {"sous_sol": "Sous-sol", "parking": "Parking, la nuit", "ruelle": "Ruelle, la nuit", "gare": "Gare, le jour",
	"boite": "Sortie de boîte, la nuit"}
var eye := Vector3(0, 1.6, 0)
var least_fov := 0.0       # champ vertical minimal : au-dessous, la photo manque de finesse
var most_width := 110.0    # champ horizontal maximal
var night := false         # assez sombre pour une lampe torche
var flare := 14.0          # force de l'éclair des tirs sur le lieu
var crowd := {}            # réglages des passants (voir Passants) ; vide s'il n'y en a pas
var ways: Array = []       # allées, du tireur vers le fond, finissant hors de vue : points (x, demi-largeur, z)
var streets: Array = []    # rues qui partent sur les côtés, en partie cachées : dernier point tout à fait visible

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

## Vrai avec le rendu avancé de Godot (voir Paramètres, Écran), faux avec le rendu simple.
static func advanced() -> bool:
	return RenderingServer.get_current_rendering_method() != "gl_compatibility"

## Personnages à prendre en compte pour les ombres.
func shade(_people: Array) -> void:
	pass

## Lueur d'un tir ; place : 0 pour le tireur, 1 pour l'adversaire ; energy nulle pour l'éteindre.
func glow(_place: int, _at: Vector3, _energy: float) -> void:
	pass

func light_up(_torch: Torche) -> void:
	pass

## Éclairage du lieu : 1 normal, 0 en panne ; il ne reste alors qu'une lueur.
func dim(_u: float) -> void:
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
	burst(p, normal, dust)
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

## Éclats arrachés par une balle : une bouffée vive, des fragments, puis un voile qui s'attarde et retombe.
func burst(at: Vector3, normal: Vector3, dust: Color, glass := false) -> void:
	add_child(Nuage.new(at + normal * .04, Color(dust, .75), .22, .55, 9 if glass else 6))
	if not glass:
		add_child(Nuage.new(at + normal * .12, Color(dust, .30), .38, 1.7))

## Bouffée de poussière, brève.
func puff(at: Vector3, color: Color) -> void:
	add_child(Nuage.new(at, Color(color, .75), .22, .7))
