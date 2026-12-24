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

static func pistol() -> Node3D:
	var n := Node3D.new()
	n.set_meta("bouche", Vector3(0, .056, .15))
	var steel := _mat(Color("1b1d20"), 0.38, 0.75)
	var frame := _mat(Color("222427"), 0.55, 0.35)
	var grip := _mat(Color("121212"), 0.85)
	n.add_child(_extrude(PackedVector2Array([Vector2(-.055, .043), Vector2(.128, .043), Vector2(.133, .05), Vector2(.133, .062),
		Vector2(.124, .071), Vector2(-.05, .071), Vector2(-.058, .062)]), .027, steel))
	n.add_child(_extrude(PackedVector2Array([Vector2(-.06, .045), Vector2(.125, .045), Vector2(.122, .03), Vector2(.052, .026), Vector2(-.04, .026)]), .025, frame))
	n.add_child(_extrude(PackedVector2Array([Vector2(-.045, .032), Vector2(.012, .032), Vector2(-.002, -.062), Vector2(-.052, -.062)]), .031, grip))
	n.add_child(_extrude(PackedVector2Array([Vector2(.008, .028), Vector2(.058, .028), Vector2(.056, -.004), Vector2(.05, -.01), Vector2(.006, -.008),
		Vector2(.006, -.003), Vector2(.046, -.004), Vector2(.05, .002), Vector2(.05, .024), Vector2(.008, .024)]), .012, frame))
	n.add_child(_extrude(PackedVector2Array([Vector2(.02, .026), Vector2(.028, .026), Vector2(.03, .006), Vector2(.025, .004)]), .008, steel))
	for z in [.122, -.046]:
		var s := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3(.005 if z > 0 else .018, .007, .007)
		s.mesh = b
		s.position = Vector3(0, .074, z)
		s.material_override = steel
		n.add_child(s)
	var bore := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = .0055
	c.bottom_radius = .0055
	c.height = .003
	bore.mesh = c
	bore.rotation.x = PI / 2
	bore.position = Vector3(0, .056, .1335)
	bore.material_override = _mat(Color.BLACK, 1.0)
	n.add_child(bore)
	return n

static func _tube(radius: float, from: float, to: float, y: float, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = to - from
	c.radial_segments = 20
	m.mesh = c
	m.rotation.x = PI / 2
	m.position = Vector3(0, y, (from + to) / 2)
	m.material_override = mat
	return m

## Fusil à pompe. « Pompe » : la partie qui coulisse, de PUMP m vers l'arrière.
const PUMP := .085

static func shotgun() -> Node3D:
	var n := Node3D.new()
	n.set_meta("bouche", Vector3(0, .062, .60))
	var steel := _mat(Color("17181a"), .42, .7)
	var poly := _mat(Color("141414"), .8)
	n.add_child(_extrude(PackedVector2Array([Vector2(-.30, .035), Vector2(-.30, -.09), Vector2(-.27, -.095), Vector2(-.07, -.03), Vector2(-.045, -.065),
		Vector2(-.01, -.06), Vector2(.0, .0), Vector2(.015, .025), Vector2(.0, .062), Vector2(-.05, .055), Vector2(-.09, .04)]), .034, poly))
	n.add_child(_extrude(PackedVector2Array([Vector2(-.02, .02), Vector2(.175, .02), Vector2(.185, .03), Vector2(.185, .075), Vector2(.17, .082), Vector2(.0, .082), Vector2(-.03, .066)]), .036, steel))
	n.add_child(_extrude(PackedVector2Array([Vector2(.005, .02), Vector2(.075, .02), Vector2(.07, -.012), Vector2(.055, -.02), Vector2(.02, -.018), Vector2(.005, -.005),
		Vector2(.012, -.002), Vector2(.024, -.012), Vector2(.053, -.013), Vector2(.064, -.008), Vector2(.067, .013), Vector2(.012, .013)]), .012, steel))
	n.add_child(_tube(.0115, .18, .60, .062, steel))
	n.add_child(_tube(.0125, .18, .52, .034, steel))
	n.add_child(_tube(.0085, .5995, .6005, .062, _mat(Color.BLACK, 1.0)))
	n.add_child(_tube(.004, .575, .59, .078, _mat(Color("c9a24a"), .3, .8)))
	var fore := Node3D.new()
	fore.name = "Pompe"
	fore.add_child(_tube(.021, .285, .43, .036, poly))
	for i in 6:
		fore.add_child(_tube(.0228, .295 + i * .022, .306 + i * .022, .036, poly))
	n.add_child(fore)
	return n

## Fusil d'assaut à crosse de bois.
static func rifle() -> Node3D:
	var n := Node3D.new()
	n.set_meta("bouche", Vector3(0, .052, .58))
	var steel := _mat(Color("1c1d1f"), .45, .65)
	var wood := _mat(Color("6b3a1c"), .5)
	n.add_child(_extrude(PackedVector2Array([Vector2(-.31, .045), Vector2(-.30, -.075), Vector2(-.27, -.075), Vector2(-.075, .012), Vector2(-.06, .052)]), .034, wood))
	n.add_child(_extrude(PackedVector2Array([Vector2(-.07, .015), Vector2(.18, .015), Vector2(.18, .07), Vector2(.16, .083), Vector2(-.04, .083), Vector2(-.07, .06)]), .034, steel))
	n.add_child(_extrude(PackedVector2Array([Vector2(-.045, .02), Vector2(.0, .02), Vector2(-.022, -.07), Vector2(-.058, -.066)]), .028, wood))
	n.add_child(_extrude(PackedVector2Array([Vector2(.075, .02), Vector2(.14, .02), Vector2(.155, -.06), Vector2(.19, -.13), Vector2(.135, -.155), Vector2(.10, -.09)]), .026, steel))
	n.add_child(_extrude(PackedVector2Array([Vector2(.005, .02), Vector2(.065, .02), Vector2(.06, -.012), Vector2(.012, -.012), Vector2(.012, -.006), Vector2(.054, -.006), Vector2(.058, .014), Vector2(.005, .014)]), .012, steel))
	n.add_child(_extrude(PackedVector2Array([Vector2(.18, .022), Vector2(.36, .028), Vector2(.36, .058), Vector2(.18, .066)]), .040, wood))
	n.add_child(_tube(.0125, .19, .36, .080, wood))
	n.add_child(_tube(.0085, .36, .58, .052, steel))
	n.add_child(_tube(.006, .36, .42, .078, steel))
	n.add_child(_extrude(PackedVector2Array([Vector2(.485, .055), Vector2(.51, .055), Vector2(.503, .105), Vector2(.492, .105)]), .010, steel))
	n.add_child(_extrude(PackedVector2Array([Vector2(.155, .08), Vector2(.185, .08), Vector2(.18, .097), Vector2(.165, .097)]), .014, steel))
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
