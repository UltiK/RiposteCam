class_name Accessoires
extends RefCounted
## Objets tenus : pistolet et téléphone, à taille réelle. Repère du pistolet : canon vers +Z, haut vers +Y, origine à la poignée.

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
