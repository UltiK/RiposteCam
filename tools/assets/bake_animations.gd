extends SceneTree
## Convertit les personnages et attitudes Rocketbox (FBX) en ressources Godot légères. Ce qui est déjà converti n'est pas refait.
## godot --headless --path game --script ../tools/assets/bake_animations.gd -- <microsoft-rocketbox>

const NAMES := ["idle_neutral_01", "idle_nervous_01", "idle_waiting_01", "idle_look_around_01", "idle_waiting_02", "cell_phone_talk_01",
	"cell_phone_textmessage", "gestic_talk_neutral_01", "gestic_listen_neutral_01", "crouch_idle", "crouch_in", "run_fast_01", "run_neutral_01",
	"run_injured", "walk_neutral_01", "walk_slow_01", "walk_fast_01", "walk_stroll_01", "walk_bruised"]
const LONGEST := 10.0      # s, au-delà une attitude est coupée (elle repart en sens inverse)

func read(path: String) -> Node:
	var doc := FBXDocument.new()
	var state := FBXState.new()
	state.handle_binary_image = GLTFState.HANDLE_BINARY_DISCARD_TEXTURES
	if doc.append_from_file(path, state) != OK:
		push_error("illisible : " + path)
		quit(1)
	return doc.generate_scene(state)

func own(n: Node, root: Node) -> void:
	for c in n.get_children():
		c.owner = root
		own(c, root)

func people(src: String) -> void:
	for d in DirAccess.get_directories_at("res://assets/personnages"):
		var out := "res://assets/personnages/%s/modele.scn" % d
		if FileAccess.file_exists(out):
			continue
		var w := d.capitalize().split(" ")
		var name := "%s_%s_%s" % ([w[0], w[1], w[2]] if w[1] == "Adult" else [w[1], w[0], w[2]])
		var scene := read(src + "/Assets/Avatars/%s/%s/Export/%s.fbx" % ["Adults" if w[1] == "Adult" else "Professions", name, name])
		var skel: Skeleton3D = scene.find_children("*", "Skeleton3D", true, false)[0]
		var raw: ImporterMeshInstance3D = skel.find_children("*", "ImporterMeshInstance3D", true, false)[0]
		var mesh := MeshInstance3D.new()
		mesh.mesh = raw.mesh.get_mesh()
		mesh.skin = raw.skin
		skel.remove_child(raw)
		skel.add_child(mesh)
		mesh.skeleton = NodePath("..")
		skel.name = "Skeleton3D"
		skel.get_parent().remove_child(skel)
		mesh.name = "Corps"
		# Les matières sont recréées par le jeu ; seul leur nom sert (body, head, opacity).
		for i in mesh.mesh.get_surface_count():
			var m := StandardMaterial3D.new()
			m.resource_name = mesh.mesh.surface_get_material(i).resource_name.get_slice("_", 1)
			mesh.mesh.surface_set_material(i, m)
		var root := Node3D.new()
		root.name = "Modele"
		skel.owner = null
		root.add_child(skel)
		own(root, root)
		var p := PackedScene.new()
		p.pack(root)
		ResourceSaver.save(p, out, ResourceSaver.FLAG_COMPRESS)
		print(d)

func _init() -> void:
	people(OS.get_cmdline_user_args()[0])
	var src: String = OS.get_cmdline_user_args()[0] + "/Assets/Animations/all_animations_max_motextr_"
	DirAccess.make_dir_recursive_absolute("res://assets/animations")
	for g in ["m", "f"]:
		var model: Node = load("res://assets/personnages/%s/modele.scn" % ("male_adult_01" if g == "m" else "female_adult_01")).instantiate()
		var skel: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
		for n in NAMES:
			var out := "res://assets/animations/%s_%s.res" % [g, n]
			var moves: bool = n.begins_with("run") or n.begins_with("walk")
			# Une même attitude n'existe pas toujours sur place (static) : à défaut, version avec déplacement.
			var found := (["xy"] if moves else ["static", "xy", "xyz"]).map(func(k): return src + "%s/%s_%s.max.fbx" % [k, g, n]).filter(FileAccess.file_exists)
			if FileAccess.file_exists(out) or found.is_empty():
				continue
			var scene := read(found[0])
			var player: AnimationPlayer = scene.find_children("*", "AnimationPlayer", true, false)[0]
			var a: Animation = player.get_animation(player.get_animation_list()[0]).duplicate(true)
			for i in range(a.get_track_count() - 1, -1, -1):
				var bone := str(a.track_get_path(i)).get_slice(":", 1)
				var kind := a.track_get_type(i)
				var keep := skel.find_bone(bone) >= 0 and (kind == Animation.TYPE_ROTATION_3D
					or (kind == Animation.TYPE_POSITION_3D and bone in ["Bip01", "Bip01 Pelvis"]))
				if keep:
					a.track_set_path(i, NodePath("Skeleton3D:" + bone))
				else:
					a.remove_track(i)
			if not moves and a.length > LONGEST:
				for tr in a.get_track_count():
					for k in range(a.track_get_key_count(tr) - 1, -1, -1):
						if a.track_get_key_time(tr, k) > LONGEST:
							a.track_remove_key(tr, k)
				a.length = LONGEST
			a.loop_mode = Animation.LOOP_LINEAR if moves else (Animation.LOOP_NONE if n == "crouch_in" else Animation.LOOP_PINGPONG)
			if moves:      # l'avance est retirée : le jeu déplace lui-même le personnage
				var tr := a.find_track(NodePath("Skeleton3D:Bip01"), Animation.TYPE_POSITION_3D)
				var first: Vector3 = a.track_get_key_value(tr, 0)
				var total: Vector3 = a.position_track_interpolate(tr, a.length) - first
				for k in a.track_get_key_count(tr):
					var u := a.track_get_key_time(tr, k) / a.length
					var p: Vector3 = a.track_get_key_value(tr, k)
					a.track_set_key_value(tr, k, Vector3(p.x - first.x - total.x * u, p.y, p.z - first.z - total.z * u))
				print("  avance : %.2f m/s" % (total.z / a.length))
			a.optimize(0.002, 0.004)
			ResourceSaver.save(a, out, ResourceSaver.FLAG_COMPRESS)
			print(g, " ", n, " : ", a.get_track_count(), " pistes, ", a.length, " s")
			scene.free()
		model.free()
	quit()
