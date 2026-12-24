class_name Cible
extends MeshInstance3D
## Cible de carton du tir chronométré : dessin métrique à tête, 45,7 x 76,2 cm, zones A, C et D. Cotes en unités de 0,635 mm depuis le
## coin haut gauche, comme dans tools/assets/dessins.py.

const DIR := "res://assets/decors/stand/"
const SIZE := Vector2(720, 1200)
const UNIT := .4572 / 720.0
const TOP := 1.78          # m, du sol au haut de la tête
const AHEAD := .014        # m, entre la face de la cible et le bloc qui la porte
const BULLET := 4.5 / .635      # rayon d'une balle de 9 mm
const NECK := 248.0        # au-dessus, la tête ; au-dessous, le torse
const OUTLINE: PackedVector2Array = [Vector2(227, 0), Vector2(493, 0), Vector2(493, 231), Vector2(629, 231), Vector2(720, 321), Vector2(720, 968),
	Vector2(598, 1200), Vector2(122, 1200), Vector2(0, 968), Vector2(0, 321), Vector2(91, 231), Vector2(227, 231)]
## Zones, de la meilleure à la moins bonne : nom, contour, rayon des coins.
const ZONES := {
	"tête": [["A", [Vector2(282, 54), Vector2(438, 54), Vector2(438, 139), Vector2(282, 139)], 14],
		["C", [Vector2(239, 12), Vector2(481, 12), Vector2(481, 248), Vector2(239, 248)], 0]],
	"torse": [["A", [Vector2(245, 330), Vector2(475, 330), Vector2(475, 769), Vector2(245, 769)], 22],
		["C", [Vector2(234, 248), Vector2(484, 248), Vector2(588, 325), Vector2(588, 773), Vector2(517, 949), Vector2(203, 949), Vector2(132, 773), Vector2(132, 325)], 16],
		["D", [Vector2(98, 248), Vector2(622, 248), Vector2(708, 333), Vector2(708, 962), Vector2(592, 1181), Vector2(128, 1181), Vector2(12, 962), Vector2(12, 333)], 16]]}
const POINTS := {"A": 5, "C": 3, "D": 1, "": -10}      # barème IPSC d'une arme de 9 mm (facteur mineur) ; vide : hors des zones
const PENALTY := 10
const HOLE := [6, .024]    # trous et pastilles : nombre dans l'image, côté d'une case en m
const PASTER := [4, .030]
static var _face: Texture2D       # gardée : un dessin à plat ne retient pas son image
var dist := 7.0
var _light := PackedVector3Array()
var _mats: Array[ShaderMaterial] = []
var _holes: Array[MeshInstance3D] = []

## Contour aux coins arrondis.
static func rounded(poly: Array, r: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in poly.size():
		var p: Vector2 = poly[i]
		var u := (poly[i - 1] - p as Vector2).normalized()
		var v := (poly[(i + 1) % poly.size()] - p as Vector2).normalized()
		var d := r / tan(acos(u.dot(v)) / 2.0)
		for k in (5 if r > 0.0 else 1):
			var t := k / 4.0
			out.append((1 - t) * (1 - t) * (p + u * d) + 2 * t * (1 - t) * p + t * t * (p + v * d))
	return out

## Où tombe un impact : partie du corps et zone. La ligne touchée donne la meilleure des deux zones.
static func judge(at: Vector2) -> Dictionary:
	var part := "tête" if at.y < NECK else "torse"
	for z in ZONES[part]:
		var line := rounded(z[1], z[2])
		if Geometry2D.is_point_in_polygon(at, line):
			return {"part": part, "zone": z[0]}
		for i in line.size():
			if at.distance_to(Geometry2D.get_closest_point_to_segment(at, line[i - 1], line[i])) <= BULLET:
				return {"part": part, "zone": z[0]}
	return {"part": part, "zone": ""}

## Un impact en quelques mots.
static func told(s: Dictionary) -> String:
	return "non vu" if s.zone == "?" else "panneau" if s.get("via") == "bois" else ("manqué" if s.zone == "" else "%s, %s" % [s.part, s.zone])

## Note d'un passage. o : consigne (voir Chrono.ORDERS). Nombre de tirs limité, comme dans les épreuves de base : les meilleurs impacts
## demandés comptent ; un impact qui manque, un tir de trop et un rechargement oublié coûtent chacun dix points. Un tir que la caméra n'a
## pas vu ne rapporte ni n'ôte rien. port : ouverture demandée (voir Barricade) ; tirer par une autre coûte dix points, une fois.
static func mark(o: Dictionary, shots: Array, loads: Array) -> Dictionary:
	var points := 0
	var need := 0
	var faults := []
	var unseen := shots.filter(func(s): return s.zone == "?").size()
	var blind := unseen
	for part in o.parts:
		var n: int = o.parts[part]
		need += n
		var got := shots.filter(func(s): return s.zone in ["A", "C", "D"] and part in ["", s.part]).map(func(s): return POINTS[s.zone])
		got.sort()
		got.reverse()
		var short := maxi(n - got.size(), 0)
		for p in got.slice(0, n):
			points += p
		var excused := mini(short, blind)
		blind -= excused
		short -= excused
		points -= PENALTY * short
		if short > 0:
			faults.append("%d %s sur %d" % [n - short, part if part else "impact", n])
	var extra := maxi(shots.size() - need, 0)
	if extra > 0:
		points -= PENALTY * extra
		faults.append("%d tir%s de trop" % [extra, "s" if extra > 1 else ""])
	if o.has("reload") and o.reload not in loads:
		points -= PENALTY
		faults.append("rechargement oublié")
	if o.has("port") and shots.any(func(s): return s.get("via", o.port) not in [o.port, "bois"]):
		points -= PENALTY
		faults.append("autre ouverture")
	return {"points": maxi(points, 0), "most": need * POINTS.A, "faults": faults, "unseen": unseen}

## light : lumière reçue aux quatre coins, en haut puis en bas, de gauche à droite.
func _init(at: float, light: PackedVector3Array) -> void:
	dist = at
	_light = light
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	position = Vector3(0, TOP, AHEAD - dist)
	var uv := PackedVector2Array()
	var points := PackedVector3Array()
	for p in OUTLINE:
		uv.append(p / SIZE)
		points.append(Vector3(p.x - SIZE.x / 2, -p.y, 0) * UNIT)
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = points
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_INDEX] = Geometry2D.triangulate_polygon(OUTLINE)
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	mesh = m
	material_override = _matter("cible.jpg", Vector4(0, 0, 1, 1), 0)

func _matter(image: String, part: Vector4, order: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://scripts/cible.gdshader")
	m.render_priority = order
	m.set_shader_parameter("skin", load(DIR + image))
	m.set_shader_parameter("part", part)
	m.set_shader_parameter("card", Vector4(-SIZE.x / 2 * UNIT, TOP, SIZE.x * UNIT, SIZE.y * UNIT))
	m.set_shader_parameter("light", _light)
	m.set_shader_parameter("flash", Vector4.ZERO)
	_mats.append(m)
	return m

## Point de la cible, en unités, touché par un tir parti de l'œil ; INF s'il ne va pas vers elle.
func struck(eye: Vector3, dir: Vector3) -> Vector2:
	if dir.z >= 0.0:
		return Vector2.INF
	var p := eye + dir * ((position.z - eye.z) / dir.z) - position
	return Vector2(p.x, -p.y) / UNIT + Vector2(SIZE.x / 2, 0)

func world(at: Vector2) -> Vector3:
	return position + Vector3(at.x - SIZE.x / 2, -at.y, 0) * UNIT

func _stick(image: String, sheet: Array, at: Vector2, order: int, turn: float) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = Vector2.ONE * sheet[1]
	var n := MeshInstance3D.new()
	n.mesh = q
	n.cast_shadow = SHADOW_CASTING_SETTING_OFF
	n.material_override = _matter(image, Vector4(randi() % int(sheet[0]) / float(sheet[0]), 0, 1.0 / sheet[0], 1), order)
	n.position = world(at) - position
	n.rotation.z = turn
	add_child(n)
	return n

func pierce(at: Vector2) -> void:
	_holes.append(_stick("trous.png", HOLE, at, 2, randf() * TAU))

## Colle une pastille sur chaque trou, un peu de travers, comme après un décompte.
func patch() -> void:
	for h in _holes:
		var at := Vector2(h.position.x, -h.position.y) / UNIT + Vector2(SIZE.x / 2, 0) + Vector2(randf_range(-4, 4), randf_range(-4, 4))
		_stick("pastilles.png", PASTER, at, 1, randf_range(-.35, .35))
		_mats.erase(h.material_override)
		h.queue_free()
	_holes.clear()

func glow(at: Vector3, energy: float) -> void:
	for m in _mats:
		m.set_shader_parameter("flash", Vector4(at.x, at.y, at.z, energy))

## La cible à plat, pour le bilan : at, coin haut gauche ; k, pixels par unité.
static func draw_flat(on: CanvasItem, at: Vector2, k: float) -> void:
	if not _face:
		_face = load(DIR + "cible.jpg")
	var points := PackedVector2Array()
	var uv := PackedVector2Array()
	for p in OUTLINE:
		points.append(at + p * k)
		uv.append(p / SIZE)
	on.draw_colored_polygon(points, Color.WHITE, uv, _face)
