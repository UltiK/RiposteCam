class_name Boite
extends Node3D
## L'entrée de la boîte de nuit, posée devant la photo : enseigne au néon, porte ouverte, cordon, et les lueurs qui battent avec la musique.
## Les vitres, dépolies, et les lueurs sur la rue sont dessinées par decor_photo.gdshader, à qui « _mat » transmet les mêmes réglages.

const PINK := Color(1.0, .13, .42)
const BLUE := Color(.16, .30, 1.0)
const DOOR := Vector3(-4.45, 0, -22.1)           # milieu du seuil
const OUT := Vector3(.14, 0, .99)                # de la façade vers la rue
## at : place ; color ; street : force sur la rue ; people : force sur les personnages.
const GLOWS := [{"at": Vector3(-4.3, 1.5, -21.2), "color": PINK, "street": 5.0, "people": 3.0},
	{"at": Vector3(-1.0, 1.4, -21.2), "color": BLUE, "street": 4.0, "people": 2.4}]
## Lettres « NOVA » : traits de tube (x1, y1, x2, y2), en m, puis l'anneau du O.
const STROKES := [Vector4(-1.62, -.3, -1.62, .3), Vector4(-1.62, .3, -1.12, -.3), Vector4(-1.12, -.3, -1.12, .3),
	Vector4(.22, .3, .5, -.3), Vector4(.5, -.3, .78, .3), Vector4(1.08, -.3, 1.36, .3), Vector4(1.36, .3, 1.64, -.3), Vector4(1.18, -.09, 1.54, -.09)]
const RING := Vector4(-.45, 0, .32, .31)         # centre, rayons

var _mat: ShaderMaterial
var _sign := ShaderMaterial.new()
var _lights: Array[OmniLight3D] = []

func _init(photo: ShaderMaterial) -> void:
	_mat = photo
	for g in GLOWS:
		var o := OmniLight3D.new()
		o.position = g.at
		o.light_color = g.color
		o.omni_range = 13.0
		o.omni_attenuation = 1.2
		add_child(o)
		_lights.append(o)
	_mat.set_shader_parameter("club_color", PackedVector3Array(GLOWS.map(func(g): return Vector3(g.color.r, g.color.g, g.color.b))))
	_raise_sign()
	_open_door()
	_hang_rope()
	pulse(.45)

## u : 0 au creux, 1 au temps fort de la musique.
func pulse(u: float) -> void:
	var level := lerpf(.55, 1.3, u)
	for i in GLOWS.size():
		_lights[i].light_energy = GLOWS[i].people * level
	_mat.set_shader_parameter("club", PackedVector4Array(GLOWS.map(func(g): return Vector4(g.at.x, g.at.y, g.at.z, g.street * level))))
	_mat.set_shader_parameter("beat", level)
	_sign.set_shader_parameter("level", lerpf(.9, 1.1, u))

func _raise_sign() -> void:
	_sign.shader = load("res://scripts/neon.gdshader")
	_sign.set_shader_parameter("strokes", PackedVector4Array(STROKES))
	_sign.set_shader_parameter("ring", RING)
	_sign.set_shader_parameter("color", PINK)
	var q := QuadMesh.new()
	q.size = Vector2(5.6, 2.4)
	_sign.set_shader_parameter("size", q.size)
	var at := Vector3(-2.95, 3.27, -21.9)
	_put(q, _sign, Transform3D(Basis.looking_at(-OUT), at))

## Vantail ouvert vers la rue, charnières à gauche.
func _open_door() -> void:
	var hinge := DOOR + Vector3(-.99, 0, .14) * .62 + OUT * .08
	var along := (OUT * .97 + Vector3(-.99, 0, .14) * .25).normalized()
	var b := Basis(along, Vector3.UP, along.cross(Vector3.UP))
	var frame := _paint(Color(.05, .045, .05), .5, .4)
	var pane := _paint(Color(.35, .33, .36), .35, 0.0)
	for part in [[Vector3(.10, 2.6, .05), Vector3(.05, 1.3, 0), frame], [Vector3(.10, 2.6, .05), Vector3(1.13, 1.3, 0), frame],
			[Vector3(1.18, .22, .05), Vector3(.59, .11, 0), frame], [Vector3(1.18, .14, .05), Vector3(.59, 2.53, 0), frame],
			[Vector3(1.0, 2.3, .02), Vector3(.59, 1.35, 0), pane]]:
		var m := BoxMesh.new()
		m.size = part[0]
		_put(m, part[2], Transform3D(b, hinge + b * (part[1] as Vector3)))

## Deux potelets chromés et leur cordon, devant la grande vitre.
func _hang_rope() -> void:
	var chrome := _paint(Color(.75, .74, .72), .22, .9)
	var velvet := _paint(Color(.32, .02, .04), .9, 0.0)
	var ends := [Vector3(-3.1, 0, -20.4), Vector3(-1.2, 0, -20.6)]
	for p: Vector3 in ends:
		for c in [[.16, .16, .03, .015], [.025, .025, .95, .49], [.045, .045, .05, .99]]:
			var m := CylinderMesh.new()
			m.top_radius = c[0]
			m.bottom_radius = c[1]
			m.height = c[2]
			_put(m, chrome, Transform3D(Basis(), p + Vector3.UP * c[3]))
	var last: Vector3 = ends[0] + Vector3.UP * .93
	for i in range(1, 13):
		var s := i / 12.0
		var next: Vector3 = (ends[0] as Vector3).lerp(ends[1], s) + Vector3.UP * (.93 - 1.3 * s * (1.0 - s))
		var m := CylinderMesh.new()
		m.top_radius = .022
		m.bottom_radius = .022
		m.height = last.distance_to(next) + .01
		m.radial_segments = 8
		m.rings = 1
		var up := (next - last).normalized()
		_put(m, velvet, Transform3D(Basis(up.cross(Vector3.BACK).normalized(), up, Vector3.BACK), (last + next) / 2))
		last = next

func _paint(color: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	return m

func _put(mesh: Mesh, mat: Material, where: Transform3D) -> void:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	n.transform = where
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)
