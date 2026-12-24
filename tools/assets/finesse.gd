extends SceneTree
## Va-et-vient entre les modèles du jeu et matieres.py.
## godot --headless --path game --script ../tools/assets/finesse.gd -- sortir <dossier>   : maillages au repos, un fichier .json par personnage
## godot --headless --path game --script ../tools/assets/finesse.gd -- rentrer <dossier>  : maillages arrondis -> assets/personnages/*/fin.res

const PEOPLE := "res://assets/personnages/"

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	for id in DirAccess.get_directories_at(PEOPLE):
		var model: Node3D = load(PEOPLE + id + "/modele.scn").instantiate()
		var skel: Skeleton3D = model.get_node("Skeleton3D")
		var body: MeshInstance3D = skel.get_node("Corps")
		if a[0] == "sortir":
			_out(id, skel, body, a[1])
		elif FileAccess.file_exists("%s/%s_fin.json" % [a[1], id]):
			_in(id, body, a[1])
		model.free()
	quit()

func _bone(skel: Skeleton3D, skin: Skin, i: int) -> int:
	return skel.find_bone(skin.get_bind_name(i)) if skin.get_bind_name(i) != &"" else skin.get_bind_bone(i)

func _flat(v: PackedVector3Array) -> PackedFloat32Array:
	return v.to_byte_array().to_float32_array()

func _threes(f: Array) -> PackedVector3Array:
	var r := PackedVector3Array()
	r.resize(f.size() / 3)
	for i in r.size():
		r[i] = Vector3(f[3 * i], f[3 * i + 1], f[3 * i + 2])
	return r

func _twos(f: Array) -> PackedVector2Array:
	var r := PackedVector2Array()
	r.resize(f.size() / 2)
	for i in r.size():
		r[i] = Vector2(f[2 * i], f[2 * i + 1])
	return r

func _out(id: String, skel: Skeleton3D, body: MeshInstance3D, dir: String) -> void:
	var names := []
	for i in body.skin.get_bind_count():
		names.append(skel.get_bone_name(_bone(skel, body.skin, i)))
	var upright: Transform3D = skel.get_bone_global_rest(_bone(skel, body.skin, 0)) * body.skin.get_bind_pose(0)
	var parts := []
	for s in body.mesh.get_surface_count():
		var m := body.mesh.surface_get_arrays(s)
		parts.append({"name": body.mesh.surface_get_material(s).resource_name, "v": Array(_flat(m[Mesh.ARRAY_VERTEX])), "n": Array(_flat(m[Mesh.ARRAY_NORMAL])),
			"rest": Array(_flat(upright * (m[Mesh.ARRAY_VERTEX] as PackedVector3Array))), "uv": Array((m[Mesh.ARRAY_TEX_UV] as PackedVector2Array).to_byte_array().to_float32_array()),
			"b": Array(m[Mesh.ARRAY_BONES]), "w": Array(m[Mesh.ARRAY_WEIGHTS]), "i": Array(m[Mesh.ARRAY_INDEX])})
	FileAccess.open("%s/%s.json" % [dir, id], FileAccess.WRITE).store_string(JSON.stringify({"bones": names, "parts": parts}))

func _in(id: String, body: MeshInstance3D, dir: String) -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("%s/%s_fin.json" % [dir, id]))
	var fine := ArrayMesh.new()
	for p in d.parts:
		var st := SurfaceTool.new()      # pour les tangentes
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _threes(p.v)
		arrays[Mesh.ARRAY_NORMAL] = _threes(p.n)
		arrays[Mesh.ARRAY_TEX_UV] = _twos(p.uv)
		arrays[Mesh.ARRAY_BONES] = PackedInt32Array(p.b)
		arrays[Mesh.ARRAY_WEIGHTS] = PackedFloat32Array(p.w)
		arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(p.i)
		st.create_from_arrays(arrays)
		st.generate_tangents()
		arrays[Mesh.ARRAY_TANGENT] = st.commit_to_arrays()[Mesh.ARRAY_TANGENT]
		arrays[Mesh.ARRAY_CUSTOM0] = PackedFloat32Array(p.rest)      # place au repos, pour les traces
		fine.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},  Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)      # pas de compression : le squelette ne la supporte pas
		var m := StandardMaterial3D.new()
		m.resource_name = p.name
		fine.surface_set_material(fine.get_surface_count() - 1, m)
	ResourceSaver.save(fine, PEOPLE + id + "/fin.res", ResourceSaver.FLAG_COMPRESS)
	print(id)
