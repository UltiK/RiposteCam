extends SceneTree
## Couleur moyenne de chaque membre des personnages, pour leur reflet sur les sols brillants (decor_photo.gdshader).
##   godot --headless --path game --script ../tools/assets/teintes.gd      écrit game/assets/personnages/teintes.json

const DIR := "res://assets/personnages/"
const TO_PART := {"Head": 1, "Neck": 1, "Finger": 5, "Hand": 5, "Forearm": 3, "UpperArm": 3, "Clavicle": 0, "Calf": 9, "Thigh": 7, "Toe": 11, "Foot": 11}

func _part(bone: String) -> int:      # même ordre que Personnage.PARTS ; gauche : le suivant
	for k in TO_PART:
		if k in bone:
			var i: int = TO_PART[k]
			return i + 1 if i > 1 and " L " in bone else i
	return 0

func _init() -> void:
	var out := {}
	for who in DirAccess.get_directories_at(DIR):
		var sum: Array[Vector3] = []
		var n: Array[float] = []
		sum.resize(13)
		n.resize(13)
		n.fill(0.0)
		var model: Node = load(DIR + who + "/modele.scn").instantiate()
		var skel: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
		for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			for s in mi.mesh.get_surface_count():
				var name: String = (mi.mesh as ArrayMesh).surface_get_name(s) + mi.mesh.surface_get_material(s).resource_name
				var kind := "head" if "head" in name else "body" if "body" in name else ""
				if not kind:
					continue
				var img := (load(DIR + who + "/%s_color.jpg" % kind) as Texture2D).get_image()
				var a := mi.mesh.surface_get_arrays(s)
				var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
				var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
				var w: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
				var per := bones.size() / uv.size()
				for v in uv.size():
					var best := 0
					for k in per:
						if w[v * per + k] > w[v * per + best]:
							best = k
					var b := bones[v * per + best]
					var bone: String = mi.skin.get_bind_name(b) if mi.skin and mi.skin.get_bind_name(b) else skel.get_bone_name(mi.skin.get_bind_bone(b) if mi.skin else b)
					var c := img.get_pixel(int(fposmod(uv[v].x, 1.0) * img.get_width()), int(fposmod(uv[v].y, 1.0) * img.get_height())).srgb_to_linear()
					var i := _part(bone)
					sum[i] += Vector3(c.r, c.g, c.b)
					n[i] += 1.0
		sum[2] = sum[0]      # d'une épaule à l'autre : le torse
		n[2] = n[0]
		out[who] = []
		for i in 13:
			var m := sum[i] / maxf(n[i], 1.0)
			out[who].append([snappedf(m.x, .001), snappedf(m.y, .001), snappedf(m.z, .001)])
		print(who, " ", n)
		model.free()
	FileAccess.open(DIR + "teintes.json", FileAccess.WRITE).store_string(JSON.stringify(out))
	quit()
