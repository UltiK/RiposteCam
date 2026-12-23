class_name Personnage
extends Node3D
## Un personnage : attitude capturée, geste calculé, objet en main, détection d'impact sur la silhouette exacte.
## Face vers +Z, pieds à l'origine.

const IDLES := ["idle_neutral_01", "idle_nervous_01", "idle_waiting_01", "idle_look_around_01"]
const RUN := "run_fast_01"
const JOG := "run_neutral_01"
const RUN_SPEED := {RUN: {"m": 5.84, "f": 5.30}, JOG: {"m": 2.88, "f": 2.77}}   # m/s, vitesse d'origine des courses capturées
const REACH := 0.42        # s, main à la ceinture
const CONTACT := 1.25      # m, distance à laquelle le couteau touche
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
var pace := 1.0            # allure de la course, 1 = vitesse réelle
var hold := 0.0            # s, couteau montré avant de courir
var held := {}             # objet -> Node3D
var resist := 1            # impacts au torse nécessaires pour l'arrêter
var taken := 0
var velocity := 0.0        # m/s vers le tireur
var eye := Vector3(0, 1.6, 0)      # œil du tireur, qu'il regarde
var _hurts: Array = []     # encaissements en cours : {t, zone, side}
var _drop_from := Vector3.INF
var _drop_push := Vector3.ZERO
var _k := 1.0              # taille par rapport au personnage de référence
var _mesh: MeshInstance3D
var _history: Array = []   # [t, poses globales des os, transform du personnage]
var _skin := {}
var _marks: Array = []
var _sex := "m"

func setup(id: String, clips := IDLES + [RUN, JOG]) -> void:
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
	for n in clips:
		lib.add_animation(n, load("res://assets/animations/%s_%s.res" % [_sex, n]))
	model.add_child(anim)
	anim.add_animation_library("", lib)
	skel.motion_scale = skel.get_bone_global_rest(skel.find_bone("Bip01")).origin.y / (0.895 if _sex == "m" else 0.923)
	skel.add_child(gestes)
	gestes.after = _after_pose
	held = {"arme": Accessoires.pistol(), "telephone": Accessoires.phone(), "couteau": Accessoires.knife()}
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
		m.roughness = 1.0
		m.metallic_specular = 0.0      # sinon les mèches scintillent à contre-jour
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
	pace = 1.0
	hold = 0.0
	resist = 1
	taken = 0
	velocity = 0.0
	_hurts.clear()
	_drop_from = Vector3.INF
	gestes.fall = 0.0
	gestes.fall_side = 1.0 if rng.randf() < 0.5 else -1.0
	gestes.bend = Vector3.ZERO
	gestes.nod = Vector3.ZERO
	gestes.drop = 0.0
	gestes.planted = true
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

func down() -> bool:
	return fall_at < INF

## Instant où l'objet, ou les mains, sont en position ; tient compte de la vitesse propre à chacun.
func done_at() -> float:
	return act_at + ((0.0 if item == "mains" and not hesitates else REACH) + pause + 0.6) / speed

## Encaisse un impact. Renvoie vrai si la personne est arrêtée : tête, ou assez d'impacts au torse.
func hurt(h: Dictionary, t: float) -> bool:
	taken += int(h.zone == "torse")
	_hurts.append({"t": t, "zone": h.zone, "side": h.side})
	if h.zone == "tête" or taken >= resist:
		fall(t)
	return down()

## Recul de sa propre arme.
func recoil(t: float) -> void:
	_hurts.append({"t": t, "zone": "recul", "side": 0.0})

## Montée en 60 ms, retour en un tiers de seconde.
static func _shock(age: float) -> float:
	return smoothstep(0.0, 0.06, age) * exp(-maxf(age - 0.06, 0.0) / 0.2)

# --- geste ------------------------------------------------------------------------

## Clés de la main droite, puis de la gauche : [instant, position, doigts, pouce, coude, flexion, index].
func _keys() -> Array:
	var hip := [Vector3(-.20, 1.00, -.15), Vector3(.15, -.85, -.35), Vector3(-.2, -.3, 1), Vector3(-.62, 1.25, -.45), .35, .35]
	var out := [Vector3(-.27, 1.10, .10), Vector3(.05, -.35, 1), Vector3(.1, 1, .3), Vector3(-.55, 1.05, -.45), .95, .55]
	var r := []
	var l := []
	var t := 0.0
	if item != "mains" or hesitates:
		t = REACH
		r.append([t] + hip)
	if hesitates:
		t += pause
		r.append([t] + hip)
	match item:
		"arme":
			r.append([t + .24] + out)
			r.append([t + .52, Vector3(-.03, 1.40, .39), Vector3(.05, .0, 1), Vector3(.05, 1, 0), Vector3(-.42, 1.05, .10), 1.0, .25])
			l.append([t + .22, Vector3(.10, 1.12, .22), Vector3(-.5, .1, 1), Vector3(0, 1, 0), Vector3(.45, 1.0, .0), .4, .4])
			l.append([t + .54, Vector3(.05, 1.365, .38), Vector3(-.42, .02, 1), Vector3(.1, 1, 0), Vector3(.42, 1.02, .10), .85, .85])
		"telephone":
			r.append([t + .24] + out)
			r.append([t + .62, Vector3(-.10, 1.27, .30), Vector3(.22, .85, .35), Vector3(-1, .2, .1), Vector3(-.36, 1.0, .05), .55, .45])
		"mains":
			r.append([t + .55, Vector3(-.36, 1.60, .20), Vector3(-.12, 1, .02), Vector3(1, .1, .1), Vector3(-.52, 1.15, .10), .12, .08])
			l.append([t + .60, Vector3(.36, 1.61, .20), Vector3(.12, 1, .02), Vector3(-1, .1, .1), Vector3(.52, 1.15, .10), .12, .08])
		"couteau":
			r.append([t + .24] + out)
			if hold >= 1.0:      # il le montre : levé près de l'épaule, lame à plat vers le tireur
				r.append([t + .60, Vector3(-.42, 1.44, .18), Vector3(.75, .10, .65), Vector3(-.10, 1, .05), Vector3(-.56, 1.10, -.05), 1.0, 1.0])
	return [r, l]

## Passe par toutes les clés sans s'y arrêter, sauf là où deux clés identiques marquent une attente.
static func _through(keys: Array, i: int, c: int, u: float):
	var a: Array = keys[i]
	var b: Array = keys[i + 1]
	var h: float = b[0] - a[0]
	var ma = a[c] * 0.0
	var mb = a[c] * 0.0
	if i > 0 and keys[i - 1][c] != a[c]:
		ma = (b[c] - keys[i - 1][c]) / (b[0] - keys[i - 1][0]) * h
	if i + 2 < keys.size() and a[c] != b[c]:
		mb = (keys[i + 2][c] - a[c]) / (keys[i + 2][0] - a[0]) * h
	var u2 := u * u
	var u3 := u2 * u
	return a[c] * (2 * u3 - 3 * u2 + 1) + ma * (u3 - 2 * u2 + u) + b[c] * (3 * u2 - 2 * u3) + mb * (u3 - u2)

## « from » : instant où cette main commence à bouger.
func _pose(keys: Array, t: float, from := 0.0) -> Dictionary:
	if keys.is_empty() or t <= from:
		return {}
	var v: Array = keys[0].slice(1)
	for i in keys.size() - 1:
		if t > keys[i][0]:
			var u := clampf((t - keys[i][0]) / (keys[i + 1][0] - keys[i][0]), 0.0, 1.0)
			for c in v.size():
				v[c] = _through(keys, i, c + 1, u)
	return {"w": smoothstep(from, keys[0][0], t), "pos": v[0] * _k, "f": v[1].normalized(), "k": v[2].normalized(), "elbow": v[3] * _k,
		"curl": clampf(v[4], 0.0, 1.1), "index": clampf(v[5], 0.0, 1.1)}

## Le buste accompagne la main : l'épaule droite recule pour saisir, puis le corps se place derrière l'arme.
func _posture(t: float) -> void:
	var start := (0.0 if item == "mains" and not hesitates else REACH) + pause
	var grab := smoothstep(0.0, REACH, t) * (1.0 - smoothstep(start, start + 0.45, t)) if start > 0.0 else 0.0
	var set_ := smoothstep(start + 0.05, start + 0.6, t)
	gestes.bend = Vector3(0.05, -0.24, 0.07) * grab
	gestes.drop = 0.012 * grab
	match item:
		"arme":
			gestes.bend += Vector3(0.17, 0.05, 0) * set_
			gestes.nod = Vector3(-0.08, 0, 0) * set_
			gestes.drop += 0.045 * set_
		"mains":
			gestes.bend += Vector3(-0.05, 0, 0) * set_
			gestes.drop += 0.02 * set_
		"telephone":
			gestes.bend += Vector3(0.04, 0, 0) * set_
	gestes.drop *= _k

func _process(delta: float) -> void:
	if skel == null or not visible:
		return
	var now := Tracker.now()
	if down():
		_fall_step(now, delta)
		return
	var t := (now - act_at) * speed if act_at < INF else 0.0
	gestes.nod = Vector3.ZERO
	gestes.bend = Vector3.ZERO
	gestes.drop = 0.0
	if t > 0.0:
		var keys := _keys()
		# La main gauche ne part qu'une fois l'objet saisi : avant, elle trahirait l'arme.
		var free := 0.0 if item == "mains" and not hesitates else REACH + pause
		gestes.hands = {"R": _pose(keys[0], t), "L": _pose(keys[1], t, free)}
		_posture(t)
		var drawn := REACH + pause
		gestes.look_w = smoothstep(0.0, 0.3, t)
		gestes.look = to_local(eye)
		if hesitates and t < drawn:      # regard fuyant pendant l'hésitation
			gestes.look = Vector3(2.2 * sin(t * 1.9), 1.3, 3)
		elif item == "telephone":        # il regarde son écran, plus le tireur
			gestes.look = gestes.look.lerp(Vector3(-.08, 1.25, .5) * _k, smoothstep(drawn + 0.2, drawn + 0.6, t))
		if held.has(item):
			held[item].visible = t >= drawn
		if item == "couteau" and t > drawn + hold * speed:
			_rush(t - drawn - hold * speed, now, delta)
	_react(now)

## Course vers le tireur, couteau en main, levé sur les derniers mètres.
func _rush(t: float, now: float, delta: float) -> void:
	var clip := RUN if pace > 0.75 else JOG
	var own: float = RUN_SPEED[clip][_sex]
	if anim.current_animation != clip:
		anim.play(clip, 0.22)
	gestes.planted = false
	var slow := 1.0
	for h in _hurts:       # chaque impact casse l'élan un instant
		slow -= (0.65 if h.zone == "jambe" else 0.45) * exp(-maxf(now - h.t, 0.0) / (0.5 if h.zone == "jambe" else 0.3))
	var top: float = RUN_SPEED[RUN][_sex] * clampf(speed, 0.9, 1.1) * pace
	var dist := Vector2(position.x, position.z).length()
	velocity = move_toward(velocity, top * clampf(slow, 0.2, 1.0), 13.0 * delta) if dist > CONTACT else 0.0
	var dir := Vector3(-position.x, 0, -position.z).normalized()
	position += dir * minf(velocity * delta, maxf(dist - CONTACT, 0.0))
	rotation.y = atan2(dir.x, dir.z)
	anim.speed_scale = clampf(velocity / own, 0.25, 1.4) if dist > CONTACT else 0.0
	gestes.bend = Vector3(0.16 * (1.0 - smoothstep(0.0, 0.9, t)), 0, 0)
	# Bras libre pendant la course, puis coup porté.
	var raised := smoothstep(4.2, 2.6, dist)
	var stab := smoothstep(2.1, CONTACT, dist)
	var arm: Dictionary = gestes.hands.R
	arm.w = maxf(1.0 - smoothstep(0.1, 0.4, t), raised)
	arm.grip = 1.0
	if raised > 0.0:
		arm.pos = Vector3(-.30, 1.62, .12).lerp(Vector3(-.06, 1.38, .52), stab) * _k
		arm.elbow = Vector3(-.62, 1.40, .05).lerp(Vector3(-.45, 1.15, .15), stab) * _k
		arm.f = Vector3(.05, .75, .65).slerp(Vector3(.1, -.15, 1).normalized(), stab)
		arm.k = Vector3(.1, .65, -.75).lerp(Vector3(.1, 1, .35), stab).normalized()
	arm.curl = 1.0
	arm.index = 1.0

## Encaissement : le corps se plie sur l'impact, l'épaule ou la jambe touchée cède, l'arme descend un instant.
func _react(now: float) -> void:
	for h in _hurts:
		var e := _shock(now - h.t)
		if e < 0.002:
			continue
		gestes.look_w *= 1.0 - 0.8 * e
		if h.zone == "recul":
			for side in gestes.hands:
				if gestes.hands[side].has("pos"):
					gestes.hands[side].pos += Vector3(0, .035, -.05) * e
					gestes.hands[side].f = (gestes.hands[side].f + Vector3(0, .22 * e, 0)).normalized()
			continue
		var s: float = h.side      # +1 si touché à sa gauche
		match h.zone:
			"torse":
				gestes.bend += Vector3(.34, .22 * s, -.10 * s) * e
				gestes.nod += Vector3(.22, 0, 0) * e
				gestes.drop += .06 * e
			"bras":
				gestes.bend += Vector3(.12, .42 * s, -.12 * s) * e
				gestes.nod += Vector3(.10, 0, 0) * e
				gestes.drop += .03 * e
			"jambe":
				gestes.bend += Vector3(.30, 0, .16 * s) * e
				gestes.drop += .15 * e
		for side in gestes.hands:
			var arm: Dictionary = gestes.hands[side]
			if arm.has("pos"):
				var own: bool = h.zone == "bras" and (side == "L") == (s > 0)
				arm.pos += Vector3(0, -.30 if own else -.14, -.10) * e

func _fall_step(now: float, delta: float) -> void:
	var t := now - fall_at
	gestes.fall = maxf(t, 0.0001)
	gestes.planted = false
	gestes.drop = 0.0
	anim.speed_scale = maxf(0.6 * (1.0 - t / 0.35), 0.0) if anim.current_animation in RUN_SPEED else 0.1
	if velocity > 0.0:           # l'élan de la course continue pendant la chute
		var dir := Vector3(-position.x, 0, -position.z).normalized()
		if Vector2(position.x, position.z).length() > 2.6:
			position += dir * velocity * delta
		velocity = maxf(velocity - 7.5 * delta, 0.0)
	if item == "couteau" and Vector2(position.x, position.z).length() < 3.0:      # tout près : il s'effondre de côté
		rotation.y += gestes.fall_side * 1.9 * delta * float(t < 0.75)
	# Les bras lâchent, puis partent vers le sol devant la tête.
	var reach := smoothstep(0.35, 0.8, t)
	for s in gestes.hands:
		var x := -1.0 if s == "R" else 1.0
		if reach > 0.0:
			var far := 0.98 if x == gestes.fall_side else 0.72
			gestes.hands[s] = {"w": reach, "pos": Vector3(x * .36, .07, far) * _k, "f": Vector3(-x * .2, -.05, 1).normalized(),
				"k": Vector3(-x, 0, 0), "elbow": Vector3(x * .75, .25, .55) * _k, "curl": .25, "index": .2}
		elif gestes.hands[s].has("w"):
			gestes.hands[s].w = gestes.hands[s].w * exp(-delta / 0.08)

## Appelé une fois la pose finale connue : objet en main, marques d'impact, historique.
func _after_pose() -> void:
	var now := Tracker.now()
	var poses: Array[Transform3D] = []
	poses.resize(skel.get_bone_count())
	for i in poses.size():
		poses[i] = skel.get_bone_global_pose(i)
	_history.append([now, poses, skel.global_transform])
	while _history.size() > 2 and now - _history[0][0] > HISTORY:
		_history.pop_front()
	if held.has(item) and held[item].visible:
		var o: Node3D = held[item]
		if down() and now - fall_at > 0.12:      # l'objet lâché tombe au sol et y reste
			var world: Transform3D = o.global_transform
			if _drop_from == Vector3.INF:
				_drop_from = world.origin
				_drop_push = Vector3(-position.x, 0, -position.z).normalized() * velocity * 0.8
			var g := now - fall_at - 0.12
			var y := maxf(_drop_from.y - 4.9 * g * g, 0.02)
			var flat := smoothstep(_drop_from.y, 0.02, y)
			o.top_level = true
			o.global_transform = Transform3D(Basis(Quaternion(world.basis.orthonormalized()).slerp(Quaternion(Vector3.UP, 0.7) * Quaternion(Vector3.BACK, PI / 2), flat)),
				Vector3(_drop_from.x, y, _drop_from.z) + _drop_push * minf(g, sqrt(_drop_from.y / 4.9)))
		else:
			var h: Transform3D = poses[skel.find_bone("Bip01 R Hand")]
			var ax := gestes.hand_axes("R", h.basis)
			var palm := ax.y.cross(ax.x)
			o.top_level = false
			if item == "couteau":
				o.transform = Transform3D(Basis(ax.y.cross(ax.x), ax.y, ax.x), h.origin + ax.x * .085 * _k + palm * .030)
			elif item == "arme":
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
	if item == "couteau":
		pts = [Vector3(0, .09, 0), Vector3(0, .13, 0), Vector3(0, .17, 0), Vector3(0, .20, 0)]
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

## Côté touché : +1 à la gauche du personnage, -1 à sa droite.
func _side(bone: int, p: Vector3) -> float:
	var n := skel.get_bone_name(bone)
	if n.contains(" L "):
		return 1.0
	return -1.0 if n.contains(" R ") else signf(p.x - gestes.at.Spine2.origin.x + 0.0001)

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
	var shown: Array = _history[0]
	for h in _history:
		if h[0] <= t:
			shown = h
	var poses: Array = shown[1]
	var place: Transform3D = shown[2]
	var inv := place.affine_inverse()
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
			var c := {"zone": zone_of(bone), "bone": bone, "dist": o.distance_to(r), "local": poses[bone].affine_inverse() * (r as Vector3), "world": place * (r as Vector3), "side": _side(bone, r)}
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
