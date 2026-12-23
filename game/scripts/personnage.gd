class_name Personnage
extends Node3D
## Un personnage : attitude capturée, geste calculé, objet en main, détection d'impact sur la silhouette exacte.
## Face vers +Z, pieds à l'origine.

const IDLES := ["idle_neutral_01", "idle_nervous_01", "idle_waiting_01", "idle_look_around_01"]
const HISTORY := 0.4       # s de poses gardées : un tir est connu avec un léger retard
const EFFECTIVE := ["tête", "torse"]

var skel: Skeleton3D
var gestes := Gestes.new()
var anim := AnimationPlayer.new()
var item := ""
var hesitates := false
var act_at := INF          # début du geste (horloge du jeu)
var fall_at := INF
var pause := 0.0
var speed := 1.0
var held := {}             # objet -> Node3D
var _k := 1.0              # taille par rapport au personnage de référence
var _mesh: MeshInstance3D
var _history: Array = []   # [t, poses globales des os, transform du personnage]
var _skin := {}
var _marks: Array = []
var _sex := "m"

func setup(id: String) -> void:
	_sex = id[0]
	var dir := "res://assets/personnages/%s/" % id
	var model: Node3D = load(dir + "modele.scn").instantiate()
	add_child(model)
	skel = model.get_node("Skeleton3D")
	_mesh = skel.get_node("Corps")
	for i in _mesh.mesh.get_surface_count():
		_mesh.set_surface_override_material(i, _material(dir, _mesh.mesh.surface_get_material(i).resource_name))
	_k = skel.get_bone_global_rest(skel.find_bone("Bip01 Head")).origin.y / 1.587
	var lib := AnimationLibrary.new()
	for n in IDLES:
		lib.add_animation(n, load("res://assets/animations/%s_%s.res" % [_sex, n]))
	model.add_child(anim)
	anim.add_animation_library("", lib)
	skel.motion_scale = skel.get_bone_global_rest(skel.find_bone("Bip01")).origin.y / (0.895 if _sex == "m" else 0.89)
	skel.add_child(gestes)
	gestes.after = _after_pose
	held = {"arme": Accessoires.pistol(), "telephone": Accessoires.phone()}
	for o in held.values():
		o.visible = false
		add_child(o)
	_prepare_skin()

func _material(dir: String, kind: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	if kind == "opacity":
		m.albedo_texture = load(dir + "opacity_color.png")
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.35
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = 0.8
		return m
	m.albedo_texture = load(dir + kind + "_color.jpg")
	m.normal_enabled = true
	m.normal_texture = load(dir + kind + "_normal.jpg")
	m.roughness = 0.62 if kind == "head" else 0.85
	m.metallic_specular = 0.35 if kind == "head" else 0.2
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

## Remet le personnage debout, au repos, pour une nouvelle manche.
func begin(what: String, hesitate: bool, rng: RandomNumberGenerator) -> void:
	item = what
	hesitates = hesitate
	act_at = INF
	fall_at = INF
	pause = rng.randf_range(0.9, 2.0) if hesitate else 0.0
	speed = rng.randf_range(0.85, 1.2)
	gestes.fall = 0.0
	gestes.look_w = 0.0
	gestes.hands = {"R": {}, "L": {}}
	for o in held.values():
		o.visible = false
	for m in _marks:
		m.node.queue_free()
	_marks.clear()
	_history.clear()
	anim.speed_scale = 1.0
	anim.play(IDLES[rng.randi() % IDLES.size()], 0.0)
	anim.seek(rng.randf_range(0.0, 3.0), true)

func fall(t: float) -> void:
	if fall_at == INF:
		fall_at = t

# --- geste ------------------------------------------------------------------------

## Clés de la main droite, puis de la gauche : [instant, position, doigts, pouce, coude, flexion, index].
func _keys() -> Array:
	var hip := [Vector3(-.20, 1.00, -.15), Vector3(.15, -.85, -.35), Vector3(-.2, -.3, 1), Vector3(-.62, 1.25, -.45), .35, .35]
	var out := [Vector3(-.27, 1.10, .10), Vector3(.05, -.35, 1), Vector3(.1, 1, .3), Vector3(-.55, 1.05, -.45), .95, .55]
	var r := []
	var l := []
	var t := 0.0
	if item != "mains" or hesitates:
		t = 0.42
		r.append([t] + hip)
	if hesitates:
		t += pause
		r.append([t] + hip)
	match item:
		"arme":
			r.append([t + .24] + out)
			r.append([t + .52, Vector3(-.03, 1.40, .39), Vector3(.05, .0, 1), Vector3(.05, 1, 0), Vector3(-.42, 1.05, .10), 1.0, .25])
			l.append([t + .10, Vector3(.10, 1.10, .22), Vector3(-.5, .1, 1), Vector3(0, 1, 0), Vector3(.45, 1.0, .0), .4, .4])
			l.append([t + .54, Vector3(.05, 1.365, .38), Vector3(-.42, .02, 1), Vector3(.1, 1, 0), Vector3(.42, 1.02, .10), .85, .85])
		"telephone":
			r.append([t + .24] + out)
			r.append([t + .58, Vector3(-.10, 1.27, .30), Vector3(.22, .85, .35), Vector3(-1, .2, .1), Vector3(-.36, 1.0, .05), .55, .45])
		"mains":
			r.append([t + .55, Vector3(-.36, 1.60, .20), Vector3(-.12, 1, .02), Vector3(1, .1, .1), Vector3(-.52, 1.15, .10), .12, .08])
			l.append([t + .60, Vector3(.36, 1.61, .20), Vector3(.12, 1, .02), Vector3(-1, .1, .1), Vector3(.52, 1.15, .10), .12, .08])
	return [r, l]

func _pose(keys: Array, t: float) -> Dictionary:
	if keys.is_empty() or t <= 0.0:
		return {}
	var a: Array = keys[0]
	var b: Array = keys[0]
	var u := 1.0
	var w := smoothstep(0.0, a[0], t)
	for i in range(1, keys.size()):
		if t > keys[i - 1][0]:
			a = keys[i - 1]
			b = keys[i]
			u = smoothstep(a[0], b[0], t) if b[0] > a[0] else 1.0
	return {"w": w, "pos": (a[1] as Vector3).lerp(b[1], u) * _k, "f": (a[2] as Vector3).normalized().slerp((b[2] as Vector3).normalized(), u),
		"k": (a[3] as Vector3).normalized().slerp((b[3] as Vector3).normalized(), u), "elbow": (a[4] as Vector3).lerp(b[4], u) * _k,
		"curl": lerpf(a[5], b[5], u), "index": lerpf(a[6], b[6], u)}

func _process(_d: float) -> void:
	if skel == null or not visible:
		return
	var now := Tracker.now()
	if fall_at < INF:
		gestes.fall = clampf((now - fall_at) / 0.75, 0.0001, 1.0)
		anim.speed_scale = 0.15
		for s in gestes.hands:
			if gestes.hands[s].has("w"):
				gestes.hands[s].w = clampf(1.0 - (now - fall_at) / 0.3, 0.0, 1.0)
		return
	if act_at == INF:
		return
	var t := (now - act_at) * speed
	var keys := _keys()
	gestes.hands = {"R": _pose(keys[0], t), "L": _pose(keys[1], t)}
	var drawn := 0.42 + pause
	gestes.look_w = smoothstep(0.0, 0.3, t)
	gestes.look = Vector3(0, 1.6, 5)
	if hesitates and t < drawn:      # regard fuyant pendant l'hésitation
		gestes.look = Vector3(2.2 * sin(t * 1.9), 1.3, 3)
	if held.has(item):
		held[item].visible = t >= drawn

## Appelé une fois la pose finale connue : objet en main, marques d'impact, historique.
func _after_pose() -> void:
	var now := Tracker.now()
	var poses: Array[Transform3D] = []
	poses.resize(skel.get_bone_count())
	for i in poses.size():
		poses[i] = skel.get_bone_global_pose(i)
	_history.append([now, poses])
	while _history.size() > 2 and now - _history[0][0] > HISTORY:
		_history.pop_front()
	if held.has(item) and held[item].visible:
		var o: Node3D = held[item]
		if fall_at < INF and now - fall_at > 0.12:
			var g := now - fall_at - 0.12      # l'objet tombe au sol
			o.position = Vector3(o.position.x, maxf(o.position.y - 9.8 * g * get_process_delta_time(), 0.02), o.position.z)
			if o.position.y <= 0.021:
				o.basis = Basis(Vector3.BACK, PI / 2) * Basis(Vector3.UP, 0.6)
		else:
			var h: Transform3D = poses[skel.find_bone("Bip01 R Hand")]
			var ax := gestes.hand_axes("R", h.basis)
			var palm := ax.y.cross(ax.x)
			if item == "arme":
				o.transform = Transform3D(Basis(ax.y.cross(ax.x), ax.y, ax.x), h.origin + ax.x * .075 * _k + palm * .032 + ax.y * .012)
			else:
				o.transform = Transform3D(Basis(ax.x.cross(-palm), ax.x, -palm), h.origin + ax.x * .125 * _k + palm * .030)
	for m in _marks:
		m.node.transform = poses[m.bone] * m.local

## Vrai dès que l'objet dépasse du corps, vu depuis l'œil. Calcul exact sur la silhouette, donc à ne pas faire à chaque image.
func exposed(eye: Vector3) -> bool:
	if not held.has(item) or not held[item].visible or _history.is_empty():
		return false
	var pts := [Vector3(0, .056, .12), Vector3(0, .056, .06), Vector3(0, .056, .0), Vector3(0, .065, -.045)]
	if item == "telephone":
		pts = [Vector3(0, .065, 0), Vector3(.03, .02, 0), Vector3(-.03, .02, 0), Vector3(0, -.06, 0)]
	var skinned := _skinned(_history[-1][1])
	var inv := skel.global_transform.affine_inverse()
	var o := inv * eye
	var free := 0
	for p in pts:
		var q: Vector3 = inv * (held[item] as Node3D).to_global(p)
		var d := (q - o).normalized()
		var far := o.distance_to(q) - .005
		var clear := true
		for k in skinned.size():
			var out: PackedVector3Array = skinned[k]
			var idx: PackedInt32Array = _skin.surfaces[k].i
			for f in range(0, idx.size(), 3):
				var a := out[idx[f]]
				if absf(a.x - q.x) > .12 or absf(a.y - q.y) > .12:
					continue
				var r = Geometry3D.ray_intersects_triangle(o, d, a, out[idx[f + 1]], out[idx[f + 2]])
				if r != null and o.distance_to(r) < far:
					clear = false
					break
			if not clear:
				break
		free += int(clear)
	return free >= 2

func muzzle() -> Vector3:
	return held.arme.to_global(Vector3(0, .056, .15))

# --- impact -----------------------------------------------------------------------

func _prepare_skin() -> void:
	var binds := []
	for i in _mesh.skin.get_bind_count():
		var b := _mesh.skin.get_bind_bone(i)
		if b < 0 or _mesh.skin.get_bind_name(i) != &"":
			b = skel.find_bone(_mesh.skin.get_bind_name(i))
		binds.append([b, _mesh.skin.get_bind_pose(i)])
	_skin.binds = binds
	_skin.surfaces = []
	for s in _mesh.mesh.get_surface_count():
		var a := _mesh.mesh.surface_get_arrays(s)
		_skin.surfaces.append({"v": a[Mesh.ARRAY_VERTEX], "b": a[Mesh.ARRAY_BONES], "w": a[Mesh.ARRAY_WEIGHTS], "i": a[Mesh.ARRAY_INDEX]})

func zone_of(bone: int) -> String:
	var n := skel.get_bone_name(bone)
	var b := bone
	while b >= 0:
		if skel.get_bone_name(b) == "Bip01 Head":
			return "tête"
		b = skel.get_bone_parent(b)
	if n == "Bip01 Neck":
		return "tête"
	for k in ["UpperArm", "Forearm", "Hand", "Finger"]:
		if n.contains(k):
			return "bras"
	for k in ["Thigh", "Calf", "Foot", "Toe"]:
		if n.contains(k):
			return "jambe"
	return "torse"

## Sommets du corps pour une pose donnée, par surface, dans le repère du squelette.
func _skinned(poses: Array) -> Array:
	var mats: Array[Transform3D] = []
	for b in _skin.binds:
		mats.append(poses[b[0]] * b[1])
	var res := []
	for s in _skin.surfaces:
		var v: PackedVector3Array = s.v
		var bones: PackedInt32Array = s.b
		var weights: PackedFloat32Array = s.w
		var n := bones.size() / v.size()
		var out := PackedVector3Array()
		out.resize(v.size())
		for i in v.size():
			var p := Vector3.ZERO
			for j in range(i * n, i * n + n):
				var w := weights[j]
				if w > 0.0:
					p += (mats[bones[j]] * v[i]) * w
			out[i] = p
		res.append(out)
	return res

## Rayon (repère monde) contre la silhouette telle qu'elle était affichée à l'instant t. Vide si à côté.
## Un tir qui traverse un bras puis le torse compte pour le torse.
func hit(origin: Vector3, dir: Vector3, t: float) -> Dictionary:
	if _history.is_empty():
		return {}
	var poses: Array = _history[0][1]
	for h in _history:
		if h[0] <= t:
			poses = h[1]
	var inv := skel.global_transform.affine_inverse()
	var o := inv * origin
	var d := (inv.basis * dir).normalized()
	var skinned := _skinned(poses)
	var best := {}
	for k in skinned.size():
		var out: PackedVector3Array = skinned[k]
		var bones: PackedInt32Array = _skin.surfaces[k].b
		var weights: PackedFloat32Array = _skin.surfaces[k].w
		var idx: PackedInt32Array = _skin.surfaces[k].i
		var n := bones.size() / out.size()
		for f in range(0, idx.size(), 3):
			var r = Geometry3D.ray_intersects_triangle(o, d, out[idx[f]], out[idx[f + 1]], out[idx[f + 2]])
			if r == null:
				continue
			var i := idx[f]
			var top := i * n
			for j in range(i * n, i * n + n):
				if weights[j] > weights[top]:
					top = j
			var bone: int = _skin.binds[bones[top]][0]
			var c := {"zone": zone_of(bone), "bone": bone, "dist": o.distance_to(r), "local": poses[bone].affine_inverse() * (r as Vector3), "world": skel.global_transform * (r as Vector3)}
			var better: bool = best.is_empty() or (c.zone in EFFECTIVE and best.zone not in EFFECTIVE)
			if better or ((c.zone in EFFECTIVE) == (best.zone in EFFECTIVE) and c.dist < best.dist):
				best = c
	return best

## Marque discrète à l'endroit touché, qui suit le corps.
func mark(h: Dictionary) -> void:
	var m := Decor.hole(0.022, Color("2a0806"))
	add_child(m)
	var pose: Transform3D = _history[-1][1][h.bone]
	var facing := Transform3D(Basis.IDENTITY, pose * (h.local as Vector3) + Vector3(0, 0, 0.012))
	_marks.append({"node": m, "bone": h.bone, "local": pose.affine_inverse() * facing})
	m.transform = facing
