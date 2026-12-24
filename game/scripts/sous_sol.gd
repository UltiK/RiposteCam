class_name SousSol
extends Decor
## Sous-sol en béton, construit à la taille du champ de vision : tout ce qui compte reste dans l'image.

static func _noise(freq: float, octaves: int, seed_: int, lo: float, hi: float, normal := false) -> ImageTexture:
	var f := FastNoiseLite.new()
	f.seed = seed_
	f.frequency = freq
	f.fractal_octaves = octaves
	var img := f.get_seamless_image(512, 512)
	if normal:
		img.convert(Image.FORMAT_RGBA8)
		img.bump_map_to_normal_map(2.0)
	else:
		img.convert(Image.FORMAT_RGB8)
		img.adjust_bcs(1.45, hi - lo, 1.0)
	img.generate_mipmaps(normal)
	return ImageTexture.create_from_image(img)

func _concrete(tint: Color, scale_: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.albedo_texture = _stain
	m.normal_enabled = true
	m.normal_texture = _bump
	m.normal_scale = 0.3
	m.roughness = rough
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * scale_
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

func _plain(c: Color, rough := .6, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m

func _box(center: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	n.mesh = b
	n.position = center
	n.material_override = mat
	add_child(n)
	return n

var _stain: ImageTexture
var _bump: ImageTexture
var back := 20.0       # distance du mur du fond
var side := 6.0        # demi-largeur de la salle
var pillar := 5.0      # écart des deux piliers du fond
var columns: Array[AABB] = []      # piliers de plus, à donner avant build ; ils arrêtent la vue et les balles
var _env := Environment.new()
var _lamps: Array[Light3D] = []
var _tubes: Array[StandardMaterial3D] = []

## half : demi-largeur visible au niveau du mur du fond.
func build(back_: float, half: float) -> void:
	back = back_
	side = maxf(half * 1.25, 4.0)
	_stain = _noise(.006, 7, 3, .0, .11)
	_bump = _noise(.09, 4, 8, 0, 1, true)
	var length := back + 4.0
	var mid := -back / 2.0 + 2.0
	var wall := _concrete(Color("c9c6be"), .35, .92)
	_box(Vector3(0, -.1, mid), Vector3(side * 2, .2, length), _concrete(Color("a3a19c"), .3, .55))
	_box(Vector3(0, 3.35, mid), Vector3(side * 2, .3, length), _concrete(Color("8f8d88"), .4, .95))
	_box(Vector3(0, 1.6, -back - .15), Vector3(side * 2, 3.3, .3), wall)
	for s in [-1.0, 1.0]:
		_box(Vector3(s * (side + .15), 1.6, mid), Vector3(.3, 3.3, length), wall)
		_box(Vector3(s * (side - .01), .55, mid), Vector3(.02, 1.1, length), _concrete(Color("5e7f8c"), .5, .7))
	_box(Vector3(0, .55, -back + .01), Vector3(side * 2, 1.1, .02), _concrete(Color("5e7f8c"), .5, .7))
	_box(Vector3(0, 1.12, -back + .012), Vector3(side * 2, .05, .024), _plain(Color("aeaa9c")))
	for c in columns:
		_box(c.get_center(), c.size, _concrete(Color("c4c1b9"), .6 if c.end.z < -3.0 else 1.7, .9))      # de près, un grain plus fin
		_box(Vector3(c.get_center().x, .5, c.get_center().z), Vector3(c.size.x + .012, 1.0, c.size.z + .012), _concrete(Color("5e7f8c"), .5, .7))
		_box(Vector3(c.get_center().x, 1.03, c.get_center().z), Vector3(c.size.x + .016, .06, c.size.z + .016), _plain(Color("d9b23a"), .7))
	# Porte de service, tuyaux, piliers.
	var dx := -half * .42
	var steel := _plain(Color("6d7378"), .45, .3)
	_box(Vector3(dx, 1.05, -back + .03), Vector3(1.06, 2.14, .06), _plain(Color("3c4043"), .5, .3))
	_box(Vector3(dx, 1.03, -back + .05), Vector3(.94, 2.05, .06), steel)
	_box(Vector3(dx + .38, 1.03, -back + .11), Vector3(.12, .025, .03), _plain(Color("c8c8c8"), .25, .9))
	_box(Vector3(dx, .16, -back + .085), Vector3(.9, .28, .01), _plain(Color("9a9da0"), .3, .8))
	var sign_ := _box(Vector3(dx, 2.34, -back + .05), Vector3(.44, .16, .06), _plain(Color("0c7a45")))
	(sign_.material_override as StandardMaterial3D).emission_enabled = true
	(sign_.material_override as StandardMaterial3D).emission = Color("064a28")
	var label := Label3D.new()
	label.text = "SORTIE"
	label.font_size = 64
	label.pixel_size = .0017
	label.outline_size = 0
	label.position = Vector3(dx, 2.335, -back + .085)
	add_child(label)
	for y in [2.75, 2.88]:
		var p := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.top_radius = .045
		c.bottom_radius = .045
		c.height = side * 2
		p.mesh = c
		p.rotation.z = PI / 2
		p.position = Vector3(0, y, -back + .12)
		p.material_override = _plain(Color("8a3b2e") if y > 2.8 else Color("9aa0a4"), .5, .2)
		add_child(p)
	var n := 0
	pillar = half * .86
	for s in [-1.0, 1.0]:
		var x: float = s * pillar
		_box(Vector3(x, 1.6, -back + 1.3), Vector3(.42, 3.3, .42), wall)
		_box(Vector3(x, .75, -back + 1.3), Vector3(.43, .9, .43), _plain(Color("a8882c"), .8))
		var l := Label3D.new()
		l.text = "B%d" % (4 + n)
		l.font_size = 96
		l.outline_size = 0
		l.pixel_size = .0022
		l.modulate = Color("22272b")
		l.position = Vector3(x, 1.72, -back + 1.3 + .216)
		l.shaded = true
		add_child(l)
		n += 1
	var line := _plain(Color("a5a196"), .9)
	for z in range(3, int(back), 3):
		_box(Vector3(half * .35, .002, -float(z)), Vector3(.1, .004, 1.6), line)
	_light()

func _light() -> void:
	var env := _env
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("101315")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("aebccb")
	env.ambient_light_energy = .42
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 1.6
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	# Une lumière principale plongeante pour l'ombre au sol, puis des plafonniers.
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-58, 28, 0)
	key.light_color = Color("fff1dc")
	key.light_energy = .6
	key.shadow_enabled = true
	key.shadow_blur = 1.6
	key.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	key.directional_shadow_max_distance = back + 2.0
	add_child(key)
	_lamps.append(key)
	for c in get_children():      # la salle ne doit pas masquer cette lumière
		if c is MeshInstance3D and (c.position.y > 3.0 or absf(c.position.x) > side):
			c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var z := -back + 2.2
	while z < 0.0:
		var tube := _box(Vector3(0, 3.16, z), Vector3(1.5, .05, .16), _plain(Color.WHITE))
		var m: StandardMaterial3D = tube.material_override
		m.emission_enabled = true
		m.emission = Color("fff6e6")
		m.emission_energy_multiplier = 2.0
		_tubes.append(m)
		tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if z < -back * .45:
			var o := OmniLight3D.new()
			o.position = Vector3(0, 2.9, z)
			o.omni_range = 8.0
			o.light_energy = .5
			o.light_color = Color("fff0d8")
			add_child(o)
			_lamps.append(o)
		z += 4.5
	for o in _lamps:
		o.set_meta("energy", o.light_energy)

func dim(u: float) -> void:
	_env.ambient_light_energy = .42 * lerpf(.10, 1.0, u)
	for o in _lamps:
		o.light_energy = o.get_meta("energy") * lerpf(.04, 1.0, u)
	for m in _tubes:
		m.emission_energy_multiplier = 2.0 * u
		m.albedo_color = Color.WHITE * lerpf(.12, 1.0, u)

func is_free(p: Vector3) -> bool:
	return absf(p.x) < side - .5 and p.z > -back + .6 and (absf(absf(p.x) - pillar) > .6 or absf(p.z + back - 1.3) > .6) \
		and not columns.any(func(c): return absf(p.x - c.get_center().x) < c.size.x / 2.0 + .3 and absf(p.z - c.get_center().z) < c.size.z / 2.0 + .3)

## Premier pilier de « columns » dans cette direction : {"far", "normal"} ; vide s'il n'y en a pas.
func struck(origin: Vector3, dir: Vector3) -> Dictionary:
	var r := {}
	for c in columns:
		var enters := -INF
		var leaves := INF
		var normal := Vector3.ZERO
		for i in 3:
			if absf(dir[i]) < 1e-9:
				if origin[i] < c.position[i] or origin[i] > c.end[i]:
					leaves = -INF
				continue
			var a := (c.position[i] - origin[i]) / dir[i]
			var b := (c.end[i] - origin[i]) / dir[i]
			if minf(a, b) > enters:
				enters = minf(a, b)
				normal = Vector3.ZERO
				normal[i] = -signf(dir[i])
			leaves = minf(leaves, maxf(a, b))
		if enters > 0.0 and enters < leaves and enters < r.get("far", INF):
			r = {"far": enters, "normal": normal}
	return r

func reach(dir: Vector3) -> float:
	return struck(eye, dir.normalized()).get("far", INF)

func impact(origin: Vector3, dir: Vector3) -> void:
	var best := INF
	var normal := Vector3.ZERO
	for w in [[Vector3(0, 0, 0), Vector3.UP], [Vector3(0, 3.2, 0), Vector3.DOWN], [Vector3(0, 0, -back + .03), Vector3.BACK],
			[Vector3(-side + .03, 0, 0), Vector3.RIGHT], [Vector3(side - .03, 0, 0), Vector3.LEFT]]:
		var down := dir.dot(w[1])
		if down < -1e-6:
			var k: float = (w[0] - origin).dot(w[1]) / down
			if k > 0.0 and k < best:
				best = k
				normal = w[1]
	var c := struck(origin, dir)
	if c and c.far < best:
		best = c.far
		normal = c.normal
	if best == INF:
		return
	pierce(origin + dir * best, normal, Color("4a4742"), Color("b9b5ab"))
