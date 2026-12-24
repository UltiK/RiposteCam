class_name Accessoires
extends RefCounted
## Objets tenus, à taille réelle. Repère des armes : canon vers +Z, haut vers +Y, origine à la poignée ; « bouche » : leur bout.

static func _mat(c: Color, rough: float, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m

## Profil (z, y) épaissi selon x.
static func _extrude(profile: PackedVector2Array, width: float, mat: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var h := width / 2.0
	if Geometry2D.is_polygon_clockwise(profile):
		profile.reverse()
	var tri := Geometry2D.triangulate_polygon(profile)
	for side in [-1.0, 1.0]:
		for i in range(0, tri.size(), 3):
			var o := [0, 1, 2] if side > 0 else [0, 2, 1]
			for k in o:
				var p := profile[tri[i + k]]
				st.add_vertex(Vector3(side * h, p.y, p.x))
	for i in profile.size():
		var a := profile[i]
		var b := profile[(i + 1) % profile.size()]
		for q in [[a, -h], [b, h], [b, -h], [a, -h], [a, h], [b, h]]:
			st.add_vertex(Vector3(q[1], q[0].y, q[0].x))
	st.generate_normals()
	var m := MeshInstance3D.new()
	m.mesh = st.commit()
	mat = mat.duplicate()
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.material_override = mat
	return m

## Matière d'arme : couleur, relief, et rugosité et métal. size : m que couvre une image répétée ; 0 : le modèle dit où elle va.
static var _skins := {}

static func _skin(name: String, size := 0.0) -> StandardMaterial3D:
	if not _skins.has(name):
		var m := StandardMaterial3D.new()
		var dir := "res://assets/armes/" + name
		m.albedo_texture = load(dir + "_color.jpg")
		m.normal_enabled = true
		m.normal_texture = load(dir + "_normal.jpg")
		m.roughness = 1.0
		m.roughness_texture = load(dir + "_orm.jpg")
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		m.metallic = 1.0
		m.metallic_texture = m.roughness_texture
		m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
		if name == "pistolet":
			m.albedo_color = Color(.55, .57, .62)
			m.metallic = .75      # plus clair ou tout en métal, il blanchissait sous la torche
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if size > 0.0:
			m.uv1_scale = Vector3.ONE / size
		_skins[name] = m
	return _skins[name]

static func _steel() -> StandardMaterial3D:
	return _skin("acier", .16)

static func _polymer() -> StandardMaterial3D:
	return _skin("polymere", .05)

static func _wood() -> StandardMaterial3D:
	return _skin("bois", .22)

## Profil (z, y) épaissi selon x, aux arêtes adoucies sur « edge » m : c'est là que l'arme accroche la lumière.
static func _solid(profile: PackedVector2Array, width: float, edge: float, mat: Material, steps := 2) -> MeshInstance3D:
	if Geometry2D.is_polygon_clockwise(profile):
		profile.reverse()
	var n := profile.size()
	var out := PackedVector2Array()      # vers l'extérieur, à chaque sommet
	for i in n:
		var a := (profile[i] - profile[posmod(i - 1, n)]).normalized()
		var b := (profile[(i + 1) % n] - profile[i]).normalized()
		var o := (a + b).normalized().rotated(-PI / 2)
		out.append(o / maxf(o.dot(a.rotated(-PI / 2)), .5))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := width / 2.0
	edge = minf(edge, h)
	var rings: Array = []      # d'un flanc à l'autre : [x, retrait, normale vers le côté]
	for side in [-1.0, 1.0]:
		for k in steps + 1:
			var t := float(k if side > 0 else steps - k) / steps * PI / 2
			rings.append([side * (h - edge + edge * sin(t)), edge * (1.0 - cos(t)), side * sin(t)])
	var corner := func(i: int, r: Array, along: Vector2) -> Array:      # [place, normale, place sur la matière]
		var p := profile[i] - out[i] * float(r[1])
		var c := cos(asin(clampf(r[2], -1.0, 1.0)))
		return [Vector3(r[0], p.y, p.x), Vector3(r[2], along.y * c, along.x * c).normalized(), Vector2(p.x, -p.y + float(r[0]))]
	var face_of := func(a: Array, b: Array, c: Array) -> void:      # tournée vers le dehors
		var flip := (b[0] - a[0] as Vector3).cross(c[0] - a[0]).dot(a[1] + b[1] + c[1]) > 0.0
		for q in ([a, c, b] if flip else [a, b, c]):
			st.set_normal(q[1])
			st.set_uv(q[2])
			st.add_vertex(q[0])
	for i in n:
		var j := (i + 1) % n
		var face := (profile[j] - profile[i]).normalized().rotated(-PI / 2)
		# D'un pan au suivant : arrondi si l'angle est doux, vif sinon.
		var before := (profile[i] - profile[posmod(i - 1, n)]).normalized().rotated(-PI / 2)
		var after := (profile[(j + 1) % n] - profile[j]).normalized().rotated(-PI / 2)
		var ni := (face + before).normalized() if face.dot(before) > .75 else face
		var nj := (face + after).normalized() if face.dot(after) > .75 else face
		for k in rings.size() - 1:
			var r: Array = rings[k]
			var s: Array = rings[k + 1]
			var near := [corner.call(i, r, ni), corner.call(j, r, nj)]
			var far := [corner.call(i, s, ni), corner.call(j, s, nj)]
			face_of.call(near[0], near[1], far[1])
			face_of.call(near[0], far[1], far[0])
	var tri := Geometry2D.triangulate_polygon(profile)
	for side in [-1.0, 1.0]:
		var r: Array = rings[0] if side < 0 else rings[-1]
		var flank := [r[0], r[1], side]
		for i in range(0, tri.size(), 3):
			face_of.call(corner.call(tri[i], flank, Vector2.ZERO), corner.call(tri[i + 1], flank, Vector2.ZERO), corner.call(tri[i + 2], flank, Vector2.ZERO))
	st.index()
	st.generate_tangents()
	var m := MeshInstance3D.new()
	m.mesh = st.commit()
	m.material_override = mat
	return m

static func _p(flat: Array) -> PackedVector2Array:
	var r := PackedVector2Array()
	for i in range(0, flat.size(), 2):
		r.append(Vector2(flat[i], flat[i + 1]))
	return r

static func _tube(radius: float, from: float, to: float, y: float, mat: Material, x := 0.0) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = to - from
	c.radial_segments = 24
	c.rings = 1
	m.mesh = c
	m.rotation.x = PI / 2
	m.position = Vector3(x, y, (from + to) / 2)
	m.material_override = mat
	return m

## Petite pièce posée sur le côté ou le dessus ; at : son milieu.
static func _block(at: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var h := size / 2
	var m := _solid(_p([-h.z, -h.y, h.z, -h.y, h.z, h.y, -h.z, h.y]), size.x, minf(size.x, minf(size.y, size.z)) * .2, mat, 1)
	m.position = at
	return m

static func _hole(radius: float, z: float, y: float) -> MeshInstance3D:
	return _tube(radius, z - .001, z + .0006, y, _mat(Color.BLACK, 1.0))

static func _guard(from: float, to: float, top: float, low: float, mat: Material) -> MeshInstance3D:      # pontet
	var t := .0032
	return _solid(_p([from, top, from, low + .010, from + .010, low, to - .014, low, to, low + .012, to + .003, top,
		to + .003 - t, top, to - t, low + .013, to - .015, low + t, from + .011, low + t, from + t, low + .011, from + t, top]), .011, .001, mat, 1)

static func _trigger(z: float, y: float, mat: Material) -> MeshInstance3D:
	return _solid(_p([z - .004, y, z + .005, y, z + .004, y - .010, z + .008, y - .022, z + .005, y - .024, z - .001, y - .012]), .007, .001, mat, 1)

static var _gun: ArrayMesh

static func pistol() -> Node3D:
	var n := Node3D.new()
	n.set_meta("bouche", Vector3(0, .061, .170))
	var model: Node3D = load("res://assets/armes/pistolet.glb").instantiate()
	for m: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if not _gun:      # le fichier n'a pas de tangentes, et le relief en a besoin
			var st := SurfaceTool.new()
			st.create_from(m.mesh, 0)
			st.generate_tangents()
			_gun = st.commit()
		m.mesh = _gun
		m.material_override = _skin("pistolet")
	n.add_child(model)
	n.add_child(_hole(.0052, .1681, .061))
	return n

## Fusil à pompe. « Pompe » : la partie qui coulisse, de PUMP m vers l'arrière.
const PUMP := .085

static func shotgun() -> Node3D:
	var n := Node3D.new()
	n.set_meta("bouche", Vector3(0, .062, .60))
	var steel := _steel()
	var poly := _polymer()
	n.add_child(_solid(_p([-.296, .036, -.300, .020, -.300, -.080, -.294, -.092, -.270, -.093, -.170, -.066, -.090, -.038, -.072, -.034, -.060, -.046, -.046, -.066, -.030, -.072,
		-.012, -.066, -.004, -.050, .000, -.020, .008, .008, .018, .024, .000, .060, -.030, .062, -.055, .054, -.090, .044]), .036, .013, poly, 4))
	n.add_child(_solid(_p([-.313, .034, -.313, -.090, -.299, -.093, -.297, .036]), .037, .006, _mat(Color("0d0d0d"), .95), 3))      # plaque de caoutchouc
	n.add_child(_solid(_p([-.028, .066, -.022, .020, .175, .020, .186, .028, .186, .074, .176, .083, .010, .083, -.010, .078]), .037, .0045, steel, 3))
	n.add_child(_block(Vector3(-.0172, .062, .088), Vector3(.004, .020, .066), _mat(Color("2c2e31"), .28, .9)))      # culasse, dans la fenêtre d'éjection
	n.add_child(_block(Vector3(0, .0205, .118), Vector3(.022, .006, .080), _mat(Color("050505"), .9)))                # par où l'on charge
	n.add_child(_guard(.004, .072, .022, -.018, poly))
	n.add_child(_trigger(.036, .020, steel))
	n.add_child(_tube(.0113, .18, .60, .062, steel))
	n.add_child(_tube(.0128, .18, .505, .034, steel))
	n.add_child(_tube(.0142, .505, .528, .034, steel))
	n.add_child(_solid(_p([.488, .024, .500, .024, .500, .072, .488, .072]), .012, .002, steel, 1))
	n.add_child(_hole(.0092, .600, .062))
	n.add_child(_block(Vector3(0, .0745, .586), Vector3(.005, .004, .010), steel))
	n.add_child(_tube(.0025, .580, .590, .0785, _mat(Color("d8b050"), .3, .9)))
	var fore := Node3D.new()
	fore.name = "Pompe"
	fore.add_child(_solid(_p([.280, .024, .290, .014, .425, .014, .436, .022, .436, .046, .426, .054, .290, .054, .280, .046]), .046, .012, poly, 4))
	for i in 9:
		fore.add_child(_solid(_p([.296 + i * .0145, .0125, .3035 + i * .0145, .0125, .3035 + i * .0145, .0525, .296 + i * .0145, .0525]), .0485, .012, poly, 3))
	for x in [-.0135, .0135]:
		fore.add_child(_block(Vector3(x, .036, .235), Vector3(.003, .008, .10), steel))
	n.add_child(fore)
	return n

## Fusil d'assaut à crosse de bois.
static func rifle() -> Node3D:
	var n := Node3D.new()
	n.set_meta("bouche", Vector3(0, .052, .58))
	var steel := _steel()
	var wood := _wood()
	n.add_child(_solid(_p([-.312, .046, -.306, -.070, -.298, -.078, -.272, -.078, -.180, -.038, -.105, .000, -.070, .012, -.062, .030, -.062, .054, -.150, .052]), .036, .014, wood, 4))
	n.add_child(_solid(_p([-.319, .046, -.313, -.074, -.302, -.080, -.308, .047]), .034, .004, steel, 2))      # plaque de couche
	n.add_child(_solid(_p([-.070, .016, .176, .016, .182, .024, .182, .058, -.062, .058, -.070, .050]), .032, .0025, steel, 2))
	n.add_child(_solid(_p([-.064, .056, .128, .056, .128, .078, .120, .084, -.040, .084, -.058, .076]), .030, .010, steel, 4))      # couvercle
	for i in 5:
		n.add_child(_solid(_p([-.020 + i * .028, .058, -.012 + i * .028, .058, -.012 + i * .028, .0855, -.020 + i * .028, .0855]), .0315, .010, steel, 3))
	n.add_child(_block(Vector3(-.0165, .052, .050), Vector3(.003, .006, .100), steel))                   # sélecteur
	n.add_child(_tube(.0035, .098, .112, .066, steel, -.022))                                              # levier d'armement
	n.add_child(_block(Vector3(-.018, .066, .100), Vector3(.012, .006, .010), steel))
	n.add_child(_solid(_p([-.046, .022, -.004, .022, -.008, -.010, -.022, -.066, -.030, -.074, -.056, -.070, -.062, -.062, -.050, -.020]), .029, .010, wood, 4))
	n.add_child(_solid(_p([.074, .020, .138, .020, .142, -.020, .152, -.062, .168, -.100, .188, -.134, .184, -.140, .140, -.160, .133, -.157, .112, -.118, .094, -.070, .080, -.022]), .026, .004, steel, 2))
	for i in 3:      # nervures du chargeur
		var k := .010 + i * .016
		n.add_child(_solid(_p([.082 + k, .000, .087 + k, .000, .093 + k, -.040, .107 + k, -.080, .131 + k, -.126, .126 + k, -.128, .101 + k, -.082, .088 + k, -.040]), .0285, .0015, steel, 1))
	n.add_child(_guard(.004, .066, .018, -.014, steel))
	n.add_child(_trigger(.034, .018, steel))
	n.add_child(_solid(_p([.182, .026, .196, .020, .350, .024, .362, .032, .362, .056, .350, .064, .196, .068, .182, .062]), .042, .014, wood, 4))
	n.add_child(_solid(_p([.196, .070, .352, .070, .352, .090, .340, .093, .206, .093, .196, .090]), .027, .012, wood, 4))
	n.add_child(_solid(_p([.150, .058, .196, .058, .196, .092, .186, .098, .164, .100, .150, .086]), .024, .002, steel, 2))      # hausse
	n.add_child(_solid(_p([.354, .040, .368, .040, .368, .094, .354, .094]), .026, .005, steel, 2))
	n.add_child(_tube(.0085, .36, .552, .052, steel))
	n.add_child(_tube(.0075, .366, .432, .081, steel))
	n.add_child(_solid(_p([.414, .042, .446, .042, .446, .062, .438, .090, .420, .092, .414, .080]), .020, .003, steel, 2))      # emprunt de gaz
	n.add_child(_solid(_p([.488, .042, .518, .042, .518, .062, .510, .074, .508, .084, .496, .084, .494, .074, .488, .062]), .018, .003, steel, 2))
	for x in [-.007, .007]:      # oreilles du guidon
		n.add_child(_solid(_p([.496, .080, .508, .080, .509, .108, .504, .112, .497, .106]), .003, .0008, steel, 1).duplicate())
		n.get_child(-1).position.x = x
	n.add_child(_block(Vector3(0, .094, .502), Vector3(.002, .022, .002), steel))
	n.add_child(_tube(.0115, .546, .580, .052, steel))
	n.add_child(_hole(.0055, .580, .052))
	n.add_child(_tube(.0028, .376, .540, .036, steel))      # baguette
	return n

## Repère du téléphone : écran vers -Z (vers son propriétaire), haut vers +Y.
static func phone() -> Node3D:
	var n := Node3D.new()
	var body := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(.073, .15, .0085)
	body.mesh = b
	body.material_override = _mat(Color("16181c"), 0.3, 0.2)
	n.add_child(body)
	var screen := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(.067, .142)
	screen.mesh = q
	screen.rotation.y = PI
	screen.position.z = -.0045
	var m := _mat(Color("9fc4ff"), 0.4)
	m.emission_enabled = true
	m.emission = Color("8fb8ff")
	m.emission_energy_multiplier = 1.2
	screen.material_override = m
	n.add_child(screen)
	var lens := MeshInstance3D.new()
	var l := BoxMesh.new()
	l.size = Vector3(.03, .032, .003)
	lens.mesh = l
	lens.position = Vector3(-.018, .054, .005)
	lens.material_override = _mat(Color("050506"), 0.1, 0.4)
	n.add_child(lens)
	return n

## Repère du couteau : lame vers +Y, tranchant vers +Z, origine au milieu du manche.
static func knife() -> Node3D:
	var n := Node3D.new()
	var steel := _mat(Color("c4c9ce"), 0.22, 0.85)
	n.add_child(_extrude(PackedVector2Array([Vector2(-.013, .058), Vector2(.014, .058), Vector2(.015, .15), Vector2(.006, .20), Vector2(-.013, .222)]), .003, steel))
	n.add_child(_extrude(PackedVector2Array([Vector2(-.014, -.058), Vector2(.013, -.058), Vector2(.015, .052), Vector2(-.014, .052)]), .02, _mat(Color("17181a"), 0.8)))
	n.add_child(_extrude(PackedVector2Array([Vector2(-.02, .05), Vector2(.023, .05), Vector2(.023, .058), Vector2(-.02, .058)]), .024, _mat(Color("2b2d30"), 0.4, 0.6)))
	return n
