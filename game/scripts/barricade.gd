class_name Barricade
extends Node3D
## Panneau de bois du stand de tir, en escalier et percé d'ouvertures, à un mètre du tireur, debout derrière sa deuxième marche. Il vise la
## cible par l'ouverture demandée : à lui de se pencher et de s'accroupir pour s'y mettre.
## La photo du stand est prise d'un point fixe : quand le tireur bouge, c'est le panneau qui se déplace devant la cible, d'autant.

const FAR := 1.0           # m, du tireur au panneau
const THICK := .018
const TALL := 2.05
const WIDE := 1.371
const REST := .43          # m, du bord gauche du panneau au tireur quand il se tient droit
const EYE := 1.6
const STEPS := [[0.0, 2.05], [.342, 1.69], [.519, 1.515], [.692, 1.17], [.863, 1.0], [1.031, .666]]      # abscisse du bord gauche, hauteur
## Ouvertures : milieu, largeur, hauteur, angle en degrés.
const HOLES := {
	"fente": [Vector2(.237, 1.583), .25, .08, -45.0],
	"carre_haut": [Vector2(.438, 1.246), .175, .175, 0.0],
	"carre_bas": [Vector2(.273, .906), .175, .175, 0.0],
	"fente_basse": [Vector2(.647, .908), .23, .06, 45.0],
	"meurtriere": [Vector2(.389, .627), .25, .058, 0.0],
	"meurtriere_basse": [Vector2(.843, .412), .25, .058, 0.0],
}
const FEET := [[Vector2(.19, 0), Vector2(.19, .235), Vector2(.45, .235), Vector2(.45, 0)], [Vector2(.587, 0), Vector2(.587, .134), Vector2(.73, .134), Vector2(.73, 0)],
	[Vector2(.871, 0), Vector2(1.033, .166), Vector2(1.219, 0)]]
## Ouvertures demandées : nom, posture, marche s'il faut tirer par-dessus.
const PORTS := {
	"fente": {"name": "fente penchée", "stance": "Debout"},
	"marche_haute": {"name": "par-dessus la marche haute", "stance": "Debout", "step": 2},
	"carre_haut": {"name": "carré du haut", "stance": "Genoux fléchis"},
	"marche_basse": {"name": "par-dessus la marche basse", "stance": "Genoux fléchis", "step": 3},
	"carre_bas": {"name": "carré du bas", "stance": "Accroupi"},
}
const STANCES := ["Debout", "Genoux fléchis", "Accroupi"]
const DOWN := .82          # m, de combien la vue descend quand le tireur est accroupi, quelle que soit sa souplesse
const FREE := .10          # m : jusque-là, elle descend comme sa tête
const WOOD := Color("c9a06a")
const ASKED := Color("ffb020")
const TAPE := .009         # m, largeur du ruban autour de l'ouverture demandée
const LAST := 40           # impacts gardés
var far := 7.0             # m, de la cible
var shift := Vector2.ZERO  # où est la tête : m vers la droite, m vers le bas
var aside := 0.0           # 1 : panneau écarté, pour laisser voir la cible
var _tape := MeshInstance3D.new()
var _mats: Array[ShaderMaterial] = []
var _marks: Array[MeshInstance3D] = []

static func outline() -> PackedVector2Array:
	var p := PackedVector2Array([Vector2.ZERO])
	for i in STEPS.size():
		p.append(Vector2(STEPS[i][0], STEPS[i][1]))
		p.append(Vector2(STEPS[i + 1][0] if i + 1 < STEPS.size() else WIDE, STEPS[i][1]))
	p.append(Vector2(WIDE, 0))
	for i in range(FEET.size() - 1, -1, -1):
		var foot: Array = FEET[i].duplicate()
		foot.reverse()
		p.append_array(PackedVector2Array(foot))
	return p

static func hole(id: String) -> PackedVector2Array:
	var h: Array = HOLES[id]
	var p := PackedVector2Array()
	for c in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1)]:
		p.append(h[0] + (c * Vector2(h[1], h[2]) / 2).rotated(deg_to_rad(h[3])))
	return p

## Par où passe un point du plan du panneau, en m depuis son coin bas gauche : une ouverture, « bois », ou « côté » s'il passe ailleurs.
static func through(p: Vector2) -> String:
	for id in HOLES:
		if Geometry2D.is_point_in_polygon(p, hole(id)):
			return id
	if Geometry2D.is_point_in_polygon(p, outline()):
		return "bois"
	for port in PORTS:
		if PORTS[port].has("step"):
			var s: Array = STEPS[PORTS[port].step]
			if p.x > s[0] and p.y > s[1]:
				return port
	return "côté"

## Où se mettre, en m vers la droite et vers le bas, pour voir par cette ouverture un point de la cible à cette hauteur.
static func stand_at(port: String, far_: float, high: float) -> Vector2:
	var p: Vector2
	if PORTS[port].has("step"):
		var s: Array = STEPS[PORTS[port].step]
		p = Vector2(s[0] + .085, s[1] + .08)
	else:
		p = HOLES[port][0]
	var k := FAR / far_
	return Vector2((p.x - REST) / (1.0 - k), EYE - (p.y - high * k) / (1.0 - k))

## De combien la vue descend quand la tête descend de d ; low : mesure prise accroupi.
static func sunk(d: float, low: float) -> float:
	return d if d <= FREE else FREE + (d - FREE) * maxf((DOWN - FREE) / (low - FREE), 1.0)

func _init(far_: float) -> void:
	far = far_
	var wood := _matter(Color.TRANSPARENT, 10)
	wood.set_shader_parameter("skin", load("res://assets/decors/stand/osb.jpg"))
	var panel := CSGPolygon3D.new()
	panel.polygon = outline()
	panel.depth = THICK
	panel.material = wood
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for id in HOLES:
		var cut := CSGPolygon3D.new()
		cut.operation = CSGShape3D.OPERATION_SUBTRACTION
		cut.polygon = hole(id)
		cut.depth = THICK * 3
		cut.position.z = THICK
		cut.material = wood
		panel.add_child(cut)
	add_child(panel)
	_tape.material_override = _matter(Color("ff6a14"), 11)
	_tape.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_tape)
	place()

func _matter(c: Color, order: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://scripts/barricade.gdshader")
	m.render_priority = order
	m.set_shader_parameter("paint", c)
	m.set_shader_parameter("flash", Vector4.ZERO)
	_mats.append(m)
	return m

func glow(at: Vector3, energy: float) -> void:
	for m in _mats:
		m.set_shader_parameter("flash", Vector4(at.x, at.y, at.z, energy))

## Coin bas gauche du panneau, la tête étant là.
func corner(head: Vector2) -> Vector3:
	var k := 1.0 - FAR / far
	return Vector3(-REST - head.x * k, head.y * k, -FAR)

func place() -> void:
	position = corner(shift) + Vector3(-2.4 * smoothstep(0.0, 1.0, aside), 0, 0)
	visible = aside < 1.0

## Entoure d'un ruban l'ouverture demandée.
func show_port(port: String) -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_normal(Vector3.BACK)
	for l in _line(port):
		var along: Vector2 = (l[1] - l[0]).normalized()
		var out := Vector2(-along.y, along.x) * TAPE      # à gauche du sens de parcours : hors de l'ouverture
		var q := [l[0] - along * TAPE, l[1] + along * TAPE, l[1] + along * TAPE + out, l[0] - along * TAPE + out]
		for i in [0, 2, 1, 0, 3, 2]:
			tool.add_vertex(Vector3(q[i].x, q[i].y, .001))
	_tape.mesh = tool.commit()

## Bords de l'ouverture, parcourus en laissant le bois à gauche.
static func _line(port: String) -> Array:
	if PORTS[port].has("step"):
		var i: int = PORTS[port].step
		var at := Vector2(STEPS[i][0], STEPS[i][1])
		var top := Vector2(at.x, STEPS[i - 1][1])
		return [[Vector2(STEPS[i + 1][0] - TAPE, at.y), at + Vector2(TAPE, 0)], [at - Vector2(0, 0), top - Vector2(0, 2 * TAPE)]]
	var h := hole(port)
	return range(4).map(func(k): return [h[k], h[(k + 1) % 4]])

## Où passe un tir parti de l'œil, la tête étant là, puis « bois » s'il touche le panneau.
func crossing(eye: Vector3, dir: Vector3, head: Vector2) -> String:
	if dir.z >= 0.0:
		return "côté"
	var id := through(_cross(eye, dir, head, 0.0))
	return "bois" if through(_cross(eye, dir, head, THICK)) == "bois" else id

func _cross(eye: Vector3, dir: Vector3, head: Vector2, deep: float) -> Vector2:
	var p := eye + dir * ((FAR + deep) / -dir.z) - corner(head)
	return Vector2(p.x, p.y)

## Trou de balle dans le bois, et ses éclats.
func pierce(eye: Vector3, dir: Vector3, head: Vector2, decor: Node3D) -> void:
	var p := _cross(eye, dir, head, 0.0)
	var h: MeshInstance3D = decor.hole(.011, Color("2b1c10"))
	(h.material_override as StandardMaterial3D).render_priority = 12
	h.position = Vector3(p.x, p.y, .002)
	add_child(h)
	_marks.append(h)
	if _marks.size() > LAST:
		_marks.pop_front().queue_free()
	decor.puff(corner(head) + Vector3(p.x, p.y, .06), Color("c8a878"))

# --- plan ---------------------------------------------------------------------------

## Le panneau à plat : l'ouverture demandée en couleur et, si on la donne, la ligne de visée vers un point de la cible à cette hauteur.
## at : coin haut gauche ; k : pixels par mètre.
static func draw_flat(c: CanvasItem, at: Vector2, k: float, port: String, sight := Vector2.INF) -> void:
	var px := func(p: Vector2) -> Vector2: return at + Vector2(p.x, TALL - p.y) * k
	var flat := func(poly: PackedVector2Array) -> PackedVector2Array: return PackedVector2Array(Array(poly).map(px))
	c.draw_colored_polygon(flat.call(outline()), WOOD)
	for id in HOLES:
		c.draw_colored_polygon(flat.call(hole(id)), ASKED if id == port else Color(.10, .11, .13))
	if PORTS[port].has("step"):
		var s: Array = STEPS[PORTS[port].step]
		var wide: float = STEPS[PORTS[port].step + 1][0] - s[0]
		c.draw_rect(Rect2(px.call(Vector2(s[0], s[1] + .16)), Vector2(wide, .16) * k), ASKED)
	if sight.is_finite():
		var p: Vector2 = px.call(sight.clamp(Vector2(-.12, 0), Vector2(WIDE, TALL + .1)))
		c.draw_circle(p, 9, Color(0, 0, 0, .7), true, -1.0, true)
		c.draw_circle(p, 6, Color.WHITE, true, -1.0, true)

## Où la ligne de visée vers le milieu de la cible traverse le panneau.
func sight(high: float) -> Vector2:
	return _cross(Vector3(0, EYE, 0), Vector3(0, high - EYE, -far), shift, 0.0)
