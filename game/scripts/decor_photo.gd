class_name DecorPhoto
extends Decor
## Lieu réel : photo panoramique plaquée sur le relief de la scène (assets/decors, fabriqués par tools/assets/decors.py).
## La caméra du jeu reste à l'endroit de la prise de vue. Le shader pose sur la photo les ombres des personnages et la torche ;
## les personnages, eux, reçoivent de vraies lumières placées comme les lampes du lieu.

const SPAN := Rect2(-52, 32, 104, 70)      # degrés : cap et hauteur du coin haut gauche, largeur, hauteur
const PEOPLE := 6                          # au plus, dans les ombres
const PARTS := [["Pelvis", "Spine2", .155], ["Neck", "Head", .095], ["RUpperArm", "LUpperArm", .085], ["RUpperArm", "RForearm", .05],
	["LUpperArm", "LForearm", .05], ["RForearm", "RHand", .042], ["LForearm", "LHand", .042], ["RThigh", "RCalf", .08], ["LThigh", "LCalf", .08],
	["RCalf", "RFoot", .052], ["LCalf", "LFoot", .052], ["RFoot", "RToe0", .042], ["LFoot", "LToe0", .042]]
## expo : exposition ; ambient, power : part de chaque lampe dans la lumière du sol, pour les ombres ; sunny : lumière du sol
## à l'ombre et au soleil. sky, energy : lumière du ciel et des lampes sur les personnages.
## left, right : bords du quai, en m de part et d'autre du tireur. glass : verrière du hall, qui passe à x mètres à droite du tireur et
## s'en rapproche de y mètres par mètre vers le fond.
const LIGHTS := {
	"ruelle": {"expo": .42, "night": true, "ambient": .20, "sky": 1.0, "lamps": [
		{"at": Vector3(-1.7, 3.6, -7.5), "size": .2, "power": 6.0, "energy": 1.9, "color": Color(1, .82, .58)},
		{"at": Vector3(-2.6, 3.4, 1.0), "size": .4, "power": 1.5, "energy": 2.4, "color": Color(1, .86, .68)}]},
	"parking": {"expo": 1.5, "night": true, "ambient": .0018, "sky": 1.0, "lamps": [
		{"at": Vector3(.65, 2.5, -13), "size": .6, "power": .42, "energy": 2.2, "color": Color(.96, 1, .8)},
		{"at": Vector3(.05, 2.4, -.75), "size": .6, "power": .25, "energy": 1.3, "color": Color(.96, 1, .8)},
		{"at": Vector3(-4, 2.5, -12.5), "size": .6, "power": .12, "energy": .6, "color": Color(.96, 1, .8)}]},
	"gare": {"left": -2.9, "right": 5.9, "expo": .38, "night": false, "ambient": .55, "sunny": [.6, 1.0], "sky": 1.45, "lamps": [
		{"at": Vector3(620, 260, -520), "size": 30.0, "power": 1.6e6, "energy": 1.2, "color": Color(1, .95, .8)}]},
	"boite": {"expo": .45, "night": true, "ambient": .13, "sky": 1.0, "lamps": [
		{"at": Vector3(8.1, 6.0, -9.5), "size": .25, "power": 37.0, "energy": 2.2, "color": Color(1, .72, .42)},
		{"at": Vector3(-14, 5.5, -1.3), "size": .25, "power": 10.0, "energy": 1.6, "color": Color(1, .74, .46)},
		{"at": Vector3(1.0, 3.0, 3.0), "size": .5, "power": 0.0, "energy": 1.2, "color": Color(1, .9, .78)}]},
	"hall": {"glass": Vector2(9.7, .42), "expo": .5, "night": false, "ambient": .75, "sky": 1.5, "lamps": [
		{"at": Vector3(420, 420, -120), "size": 130.0, "power": 2.2e5, "energy": .55, "color": Color(1, .98, .94)}]},
	"stand": {"expo": .5, "night": false, "ambient": 1.0, "sky": 1.0, "lamps": []},
}
const BLOCK := Rect2(-.62, .22, 1.24, 1.90)      # m, face du bloc balistique du stand de tir
const BASE := .16                                # m, avancée de son socle
## Passants. count : combien à la fois ; cast : personnages chargés ; from, to : distances où ils se trouvent d'abord ; talk : part
## des scènes avec une conversation ; ways : allées, du tireur vers le fond, finissant hors de vue (x, demi-largeur, z).
const CROWDS := {
	"ruelle": {"count": [1, 2], "cast": 3, "from": 8.0, "to": 20.0, "talk": 0.0, "ways": [
		[Vector3(-.2, 1.2, -8), Vector3(-.1, 1.7, -13), Vector3(.9, 1.4, -18), Vector3(1.6, 1.2, -22), Vector3(2.4, 1.1, -27),
			Vector3(2.9, .8, -30), Vector3(5.8, .4, -32.5)]]},
	"gare": {"count": [3, 5], "cast": 5, "from": 7.0, "to": 18.0, "talk": .5, "ways": [
		[Vector3(-.9, 1.7, -7), Vector3(-.9, 1.7, -15), Vector3(.2, 1.8, -20), Vector3(1.2, 2.0, -30), Vector3(.9, 1.3, -35), Vector3(4.6, .4, -40)],
		[Vector3(4.6, 1.0, -7), Vector3(4.4, 1.2, -11), Vector3(4.9, .8, -15), Vector3(5.5, .3, -20), Vector3(8.8, .3, -37)]]},
	"boite": {"count": [3, 6], "cast": 6, "from": 7.0, "to": 20.0, "talk": .7, "ways": [
		[Vector3(-1.5, 1.7, -7), Vector3(-2.5, 1.5, -14), Vector3(-4.0, .8, -19), Vector3(-4.4, .4, -21.5), Vector3(-3.75, .1, -27.3)]]},
}
## Allées des lieux sans passants : elles finissent hors de vue.
const WAYS := {"parking": [[Vector3(-1.2, 1.4, -6), Vector3(-1.2, 1.4, -14), Vector3(-3.4, .2, -17), Vector3(-5.0, .1, -17)],
	[Vector3(1.2, 1.4, -6), Vector3(1.2, 1.4, -14), Vector3(3.5, .2, -17), Vector3(5.05, .1, -17)]],
	"hall": [[Vector3(-1.6, .2, -11.5), Vector3(-3.9, .1, -11.9)], [Vector3(-.5, .3, -16), Vector3(-5.5, .1, -17)]]}      # derrière l'armoire, au fond de l'allée
## Rues de part et d'autre de la boîte de nuit, derrière les voitures garées.
const STREETS := {"boite": [Vector3(-4.6, 0, -16), Vector3(5.2, 0, -17)]}
const DARK := .06          # part de lumière qui reste pendant une panne
var _mat := ShaderMaterial.new()
var _env := Environment.new()
var _lamps: Array[Light3D] = []
var _bright := 1.0         # voir dim()
var _sky := 1.0
var _relief: Image
var _normals: Image
var _light: Image
var _tint := Vector3.ONE
var _expo := 1.0
var _left := -INF
var _right := INF
var _glass := Vector2(INF, 0)
var _flash := PackedVector4Array([Vector4.ZERO, Vector4.ZERO])
var _shoes := {}      # squelette -> chaussures, pour les ombres
var _club: Boite
var _dir := ""
var _info := {}
var _block := 0.0          # distance du bloc et de sa cible ; nul sans bloc

func _init(place: String) -> void:
	var dir := "res://assets/decors/%s/" % place
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "lieu.json"))
	_dir = dir
	_info = info
	eye.y = info.eye
	least_fov = 30.0
	most_width = 98.0
	var l: Dictionary = LIGHTS[place]
	night = l.night
	flare = l.get("flare", 14.0 if night else 6.0)
	_expo = l.expo
	_left = l.get("left", -INF)
	_right = l.get("right", INF)
	_glass = l.get("glass", _glass)
	crowd = CROWDS.get(place, {})
	ways = crowd.get("ways", WAYS.get(place, []))
	streets = STREETS.get(place, [])
	_tint = Vector3(info.tint[0], info.tint[1], info.tint[2])
	var maps := {"photo": "photo.jpg", "light_map": "lumiere.exr", "relief": "relief.exr", "normals": "normales.png"}
	for k in maps:
		_mat.set_shader_parameter(k, load(dir + maps[k]))
	_relief = (load(dir + "relief.exr") as Texture2D).get_image()
	_normals = (load(dir + "normales.png") as Texture2D).get_image()
	_light = (load(dir + "lumiere.exr") as Texture2D).get_image()
	_mat.shader = load("res://scripts/decor_photo.gdshader")
	_mat.set_shader_parameter("span", Vector4(SPAN.position.x, SPAN.position.y, SPAN.size.x, SPAN.size.y))
	if info.has("close"):
		_finer("near", "proche.jpg", info.close)
		least_fov = 0.0
	_mat.set_shader_parameter("eye", eye)
	_mat.set_shader_parameter("tint", _tint)
	_mat.set_shader_parameter("expo", _expo)
	_mat.set_shader_parameter("ambient", l.ambient)
	var sunny: Array = l.get("sunny", [-2.0, -1.0])
	_mat.set_shader_parameter("sunny", Vector2(sunny[0], sunny[1]))
	var lamps := PackedVector4Array()
	var power := PackedFloat32Array()
	for i in 3:
		var on: bool = i < l.lamps.size()
		var at: Vector3 = l.lamps[i].at if on else Vector3.UP
		lamps.append(Vector4(at.x, at.y, at.z, l.lamps[i].size if on else 1.0))
		power.append(l.lamps[i].power if on else 0.0)
	_mat.set_shader_parameter("lamp", lamps)
	_mat.set_shader_parameter("power", power)
	_mat.set_shader_parameter("flash", _flash)
	var cones := PackedVector4Array()
	for c in Torche.CONE:
		cones.append(Vector4(c[0], cos(deg_to_rad(c[1])), c[2], Torche.DECAY))
	_mat.set_shader_parameter("torch_cone", cones)
	_mat.set_shader_parameter("torch_color", Vector3(Torche.COLOR.r, Torche.COLOR.g, Torche.COLOR.b))

	var screen := MeshInstance3D.new()
	screen.mesh = QuadMesh.new()
	screen.material_override = _mat
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	screen.custom_aabb = AABB(Vector3.ONE * -100, Vector3.ONE * 200)
	add_child(screen)
	_light_people(l, load(dir + "ciel.exr"))
	if place == "boite":
		_club = Boite.new(_mat)
		add_child(_club)

func _finer(name: String, file: String, s: Array) -> void:
	_mat.set_shader_parameter(name + "_photo", load(_dir + file))
	_mat.set_shader_parameter(name + "_span", Vector4(s[0], s[1], s[2], s[3]))

## Stand de tir : pose le bloc balistique à « far » mètres et renvoie la lumière que reçoit sa cible (voir Cible).
func block(far: float) -> PackedVector3Array:
	var b: Dictionary = _info.blocks[str(roundi(far))]
	_block = far
	_finer("block", "bloc_%d.jpg" % far, b.span)
	_mat.set_shader_parameter("block_foot", minf(.4, b.span[3] - b.span[1] - rad_to_deg(atan(eye.y / (far - BASE)))))
	var r := PackedVector3Array()
	for c in b.light:
		r.append(Vector3(c[0], c[1], c[2]) * _expo)
	return r

func _light_people(l: Dictionary, sky_map: Texture2D) -> void:
	var env := _env
	_sky = l.sky
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.sky = Sky.new()
	var sky := PanoramaSkyMaterial.new()
	sky.panorama = sky_map
	env.sky.sky_material = sky
	env.sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.background_energy_multiplier = l.sky      # avec un ciel, c'est elle qui règle la lumière ambiante
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	for q in l.lamps:
		var o: Light3D
		if q.at.length() > 100.0:
			o = DirectionalLight3D.new()
			o.look_at_from_position(q.at, Vector3.ZERO)
			o.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
			o.directional_shadow_max_distance = 25.0
		else:
			o = OmniLight3D.new()
			o.position = q.at
			o.omni_range = 40.0
			o.omni_attenuation = 1.0
		o.light_color = q.color
		o.light_energy = q.energy
		o.shadow_enabled = q == l.lamps[0]
		add_child(o)
		o.set_meta("energy", q.energy)
		_lamps.append(o)

# --- relief -----------------------------------------------------------------------

## Pixel d'une carte du lieu dans une direction donnée ; négatif hors de la photo.
func _pixel(map: Image, dir: Vector3) -> Color:
	var u := (rad_to_deg(atan2(dir.x, -dir.z)) - SPAN.position.x) / SPAN.size.x
	var v := (SPAN.position.y - rad_to_deg(atan2(dir.y, Vector2(dir.x, dir.z).length()))) / SPAN.size.y
	if u < 0.0 or u >= 1.0 or v < 0.0 or v >= 1.0:
		return Color(-1, -1, -1)
	return map.get_pixel(int(u * map.get_width()), int(v * map.get_height()))

func is_free(p: Vector3) -> bool:
	if p.x < _left or p.x > minf(_right, _glass.x + _glass.y * p.z):
		return false
	for side in [-.3, 0.0, .3]:
		var foot := p + Vector3(side, 0, 0) - eye
		if absf(_pixel(_relief, foot).r - foot.length()) > .04 * foot.length() + .1:      # le sol doit y être visible
			return false
		for h in [.5, 1.1, 1.75]:
			var q := foot + Vector3(0, h, 0)
			if _pixel(_relief, q).r < q.length() + .15:                                    # et rien devant le corps
				return false
	return true

func reach(dir: Vector3) -> float:
	var d := _pixel(_relief, dir).r
	return d if d > 0.0 else INF

func impact(origin: Vector3, dir: Vector3) -> void:
	if _block > 0.0 and dir.z < 0.0:
		var at := origin - dir * (_block / dir.z)
		if BLOCK.has_point(Vector2(at.x, at.y)):
			pierce(at, Vector3.BACK, Color(.24, .24, .24), Color(.3, .3, .31))
			return
	var d := _pixel(_relief, dir).r
	if d <= 0.0 or d > 60.0:
		return
	var c := _pixel(_normals, dir)
	var normal := (Vector3(c.r, c.g, c.b) * 2.0 - Vector3.ONE).normalized()
	var l := minf(_pixel(_light, dir).r * _expo * .33, .2)
	pierce(origin + dir * d, normal, Color(_tint.x * l, _tint.y * l, _tint.z * l).linear_to_srgb(), Color("b9b0a2"))

# --- ombres et lumières posées sur la photo ---------------------------------------

func shade(people: Array) -> void:
	var a := PackedVector4Array()
	var b := PackedVector4Array()
	var balls := PackedVector4Array()
	for p: Personnage in people.slice(0, PEOPLE):
		var at := p.gestes.at
		if at.is_empty():
			continue
		if not _shoes.has(p.skel):
			_shoes[p.skel] = {"R": _shoe(p.skel, "R"), "L": _shoe(p.skel, "L")}
		var world := p.skel.global_transform
		var c := world * (at.Pelvis.origin as Vector3)
		balls.append(Vector4(c.x, c.y, c.z, 1.15))
		for part in PARTS:
			var from: Vector3 = at[part[0]].origin
			var to: Vector3 = at[part[1]].origin
			if part[1] == "Head":      # l'os s'arrête à la base du crâne
				from = to
				to += (to - at.Neck.origin).normalized() * .11
			elif part[1].ends_with("Toe0"):      # la chaussure, jusqu'à la semelle
				var shoe: Array = _shoes[p.skel][part[1][0]]
				from = at[part[0]] * (shoe[0] as Vector3)
				to = at[part[0]] * (shoe[1] as Vector3)
			from = world * from
			to = world * to
			a.append(Vector4(from.x, from.y, from.z, part[2]))
			b.append(Vector4(to.x, to.y, to.z, 0))
	_mat.set_shader_parameter("people", balls.size())
	balls.resize(PEOPLE)
	a.resize(PEOPLE * PARTS.size())
	b.resize(PEOPLE * PARTS.size())
	_mat.set_shader_parameter("ball", balls)
	_mat.set_shader_parameter("part_a", a)
	_mat.set_shader_parameter("part_b", b)

## Talon et bout de la chaussure dans le repère de l'os du pied, d'après la pose de repos, où la semelle est au sol.
static func _shoe(sk: Skeleton3D, side: String) -> Array:
	var foot := sk.get_bone_global_rest(sk.find_bone("Bip01 %s Foot" % side))
	var toe := sk.get_bone_global_rest(sk.find_bone("Bip01 %s Toe0" % side)).origin
	var ahead := Vector3(toe.x - foot.origin.x, 0, toe.z - foot.origin.z).normalized() * .035
	var inv := foot.affine_inverse()
	return [inv * (Vector3(foot.origin.x, .042, foot.origin.z) - ahead), inv * (Vector3(toe.x, .042, toe.z) + ahead)]

func glow(place: int, at: Vector3, energy: float) -> void:
	var f := Vector4(at.x, at.y, at.z, energy)
	if _flash[place] != f:
		_flash[place] = f
		_mat.set_shader_parameter("flash", _flash)

func dim(u: float) -> void:
	_bright = lerpf(DARK, 1.0, u)
	_mat.set_shader_parameter("expo", _expo * _bright)
	_env.background_energy_multiplier = _sky * _bright
	for o in _lamps:
		o.light_energy = o.get_meta("energy") * (u if u > 0.0 else 0.0)

func light_up(torch: Torche) -> void:
	var at := torch.global_position
	_mat.set_shader_parameter("torch_at", Vector4(at.x, at.y, at.z, float(torch.lit)))
	_mat.set_shader_parameter("torch_dir", -torch.global_basis.z)

func pulse(u: float) -> void:
	if _club:
		_club.pulse(u)
