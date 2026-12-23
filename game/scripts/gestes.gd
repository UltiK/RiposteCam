class_name Gestes
extends SkeletonModifier3D
## Gestes ajoutés à l'attitude capturée : buste, bras, doigts, regard, encaissement, à genoux ; ou pose du corps qui tombe.
## Repère du squelette : face vers +Z, droite du personnage vers -X.

const SIDES := ["R", "L"]
var hands := {"R": {}, "L": {}}      # consigne : w (poids), pos, f (vers les doigts), k (vers le pouce), curl, index, elbow
var look := Vector3(0, 1.6, 5)       # point regardé
var look_w := 0.0
var kneel := 0.0                     # 0 debout, 1 à genoux
var body: Chute = null               # corps qui tombe ; nul tant qu'il tient debout ou à genoux
var bend := Vector3.ZERO             # inclinaison du buste (avant, vers sa gauche, roulis), en radians
var nod := Vector3.ZERO              # idem pour la tête, en plus du buste ; le regard l'emporte
var jolt := Vector3.ZERO             # secousse de la tête, en plus du regard
var drop := 0.0                      # fléchissement des genoux, en m
var lean := 0.0                      # roulis du bassin, en radians
var at := {}                         # poses finales des os utiles, relues par la détection d'impact et les accessoires
var rest := {}                       # les mêmes au repos
var after := Callable()              # appelé quand la pose finale est prête
var _id := {}
var _frame := {}
var _slack := {}                     # au début de la chute, écart entre l'orientation de chaque os et celle du corps qui tombe
var _ready_bones := false

func _bones(sk: Skeleton3D) -> void:
	for b in ["Bip01", "Pelvis", "Spine", "Spine1", "Spine2", "Neck", "Head"]:
		_id[b] = sk.find_bone(b if b == "Bip01" else "Bip01 " + b)
	for s in SIDES:
		for b in ["UpperArm", "Forearm", "Hand", "Thigh", "Calf", "Foot", "Toe0"]:
			_id[s + b] = sk.find_bone("Bip01 %s %s" % [s, b])
		for i in 5:
			for j in ["", "1", "2"]:
				_id["%sF%d%s" % [s, i, j]] = sk.find_bone("Bip01 %s Finger%d%s" % [s, i, j])
		var h := sk.get_bone_global_rest(_id[s + "Hand"])
		var f := (sk.get_bone_global_rest(_id[s + "F2"]).origin - h.origin).normalized()
		var k := sk.get_bone_global_rest(_id[s + "F1"]).origin - sk.get_bone_global_rest(_id[s + "F4"]).origin
		_frame[s] = _axes(f, k).inverse() * h.basis.orthonormalized()
	for b in _id:
		if _is_main(b):
			rest[b] = sk.get_bone_global_rest(_id[b])
	_ready_bones = true

static func _is_main(b: String) -> bool:
	return not b.contains("F") or b.ends_with("Forearm") or b.ends_with("Foot")

static func _axes(f: Vector3, k: Vector3) -> Basis:
	f = f.normalized()
	k = (k - f * k.dot(f)).normalized()
	return Basis(f, k, f.cross(k))

static func _turn(from: Vector3, to: Vector3) -> Basis:
	from = from.normalized()
	to = to.normalized()
	if from.dot(to) > 0.99999:
		return Basis.IDENTITY
	return Basis(Quaternion(from, to))

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	if not _ready_bones:
		_bones(sk)
	var g := func(b: String) -> Transform3D: return sk.get_bone_global_pose(_id[b])
	if body:
		_lay(sk, g)
	else:
		_slack.clear()
		_body(sk, g)
	if look_w > 0.0 and not body:
		var h: Transform3D = g.call("Head")
		var fwd: Vector3 = h.basis * (sk.get_bone_global_rest(_id.Head).basis.inverse() * Vector3.BACK)
		var turn := Quaternion(_turn(fwd, look - h.origin))
		h.basis = Basis(Quaternion.IDENTITY.slerp(turn, look_w * 0.85)) * h.basis
		sk.set_bone_global_pose(_id.Head, h)
	if jolt != Vector3.ZERO and not body:
		_rotate(sk, g, "Head", jolt)
	var sway: Vector3 = g.call("Spine2").origin - rest.Spine2.origin      # les mains suivent le buste
	for s in SIDES:
		var c: Dictionary = hands[s]
		if c.get("w", 0.0) > 0.001:
			_limb(sk, s + "UpperArm", s + "Forearm", s + "Hand", c.pos + sway, c.elbow + sway, c.w)
			var h: Transform3D = g.call(s + "Hand")
			var goal := _axes(c.f, c.k) * (_frame[s] as Basis)
			h.basis = Basis(Quaternion(h.basis.orthonormalized()).slerp(Quaternion(goal.orthonormalized()), c.w))
			sk.set_bone_global_pose(_id[s + "Hand"], h)
			_fingers(sk, s, c, c.w)
		elif c.get("grip", 0.0) > 0.0:      # bras libre, mais main fermée sur l'objet
			_fingers(sk, s, c, c.grip)
	for b in rest:
		at[b] = g.call(b)
	if after.is_valid():
		after.call()

## Parmi les poses de tous les os, celles des os utiles, par nom.
func named(poses: Array) -> Dictionary:
	var r := {}
	for b in rest:
		r[b] = poses[_id[b]]
	return r

## Axes de la main : x vers les doigts, y vers le pouce.
func hand_axes(s: String, hand: Basis) -> Basis:
	return hand.orthonormalized() * (_frame[s] as Basis).inverse()

## Deux os vers une cible, avec le coude (ou le genou) attiré vers « pole ».
func _limb(sk: Skeleton3D, a: String, b: String, c: String, goal: Vector3, pole: Vector3, w: float) -> void:
	var ta := sk.get_bone_global_pose(_id[a])
	var tb := sk.get_bone_global_pose(_id[b])
	var tc := sk.get_bone_global_pose(_id[c])
	var l1 := ta.origin.distance_to(tb.origin)
	var l2 := tb.origin.distance_to(tc.origin)
	goal = tc.origin.lerp(goal, w)
	pole = tb.origin.lerp(pole, w)
	var dir := goal - ta.origin
	var d := clampf(dir.length(), absf(l1 - l2) + 0.01, (l1 + l2) * 0.995)
	dir = dir.normalized()
	var x := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var side := pole - ta.origin
	side = (side - dir * side.dot(dir)).normalized()
	var mid := ta.origin + dir * x + side * sqrt(maxf(l1 * l1 - x * x, 0.0))
	ta.basis = _turn(tb.origin - ta.origin, mid - ta.origin) * ta.basis
	sk.set_bone_global_pose(_id[a], ta)
	tb = sk.get_bone_global_pose(_id[b])
	tc = sk.get_bone_global_pose(_id[c])
	tb.basis = _turn(tc.origin - tb.origin, ta.origin + dir * d - tb.origin) * tb.basis
	sk.set_bone_global_pose(_id[b], tb)

func _fingers(sk: Skeleton3D, s: String, c: Dictionary, w: float) -> void:
	w = maxf(w, c.get("grip", 0.0))
	var axis := hand_axes(s, sk.get_bone_global_pose(_id[s + "Hand"]).basis).y * (1.0 if s == "R" else -1.0)
	for i in range(1, 5):
		var amount: float = c.get("index", c.curl) if i == 1 else c.curl
		for j in ["", "1", "2"]:
			var id: int = _id["%sF%d%s" % [s, i, j]]
			var open := sk.get_bone_rest(id).basis.get_rotation_quaternion()
			sk.set_bone_pose_rotation(id, sk.get_bone_pose_rotation(id).slerp(open, w))
			var t := sk.get_bone_global_pose(id)
			t.basis = Basis(axis, amount * w * (1.25 if j == "" else 1.45)) * t.basis
			sk.set_bone_global_pose(id, t)

## Buste et genoux. L'os Spine porte aussi les cuisses : on ne tourne que les vertèbres au-dessus.
func _body(sk: Skeleton3D, g: Callable) -> void:
	if drop > 0.0005 or kneel > 0.0 or lean != 0.0:
		var root: Transform3D = g.call("Bip01")
		var feet := [g.call("RFoot"), g.call("LFoot")]
		var size: float = rest.Bip01.origin.y / 0.895
		root.origin.y -= drop
		root.origin.x += bend.z * -0.05
		root.origin = root.origin.lerp(Vector3(root.origin.x, 0.455 * size, root.origin.z - 0.02 * size), kneel)
		root.basis = Basis(Vector3.BACK, lean) * Basis(Vector3.RIGHT, 0.10 * kneel) * root.basis
		sk.set_bone_global_pose(_id.Bip01, root)
		for i in 2:      # les pieds restent où ils étaient ; à genoux, sur la pointe des pieds
			var foot: Transform3D = feet[i]
			foot.origin = foot.origin.lerp(Vector3(foot.origin.x, 0.17 * size, foot.origin.z - 0.30 * size), kneel)
			foot.basis = Basis(Vector3.RIGHT, 1.3 * kneel) * foot.basis
			_plant(sk, g, SIDES[i], foot)
			if kneel > 0.0:
				_rotate(sk, g, SIDES[i] + "Toe0", Vector3(-1.3 * kneel, 0, 0))
	if bend != Vector3.ZERO:
		for b in ["Spine1", "Spine2"]:
			_rotate(sk, g, b, bend * 0.5)
	if nod != Vector3.ZERO:
		_rotate(sk, g, "Head", nod)

func _rotate(sk: Skeleton3D, g: Callable, b: String, r: Vector3) -> void:
	var t: Transform3D = g.call(b)
	t.basis = Basis.from_euler(r) * t.basis
	sk.set_bone_global_pose(_id[b], t)

func _plant(sk: Skeleton3D, g: Callable, s: String, foot: Transform3D) -> void:
	var front: Vector3 = (g.call(s + "Calf").origin + Vector3(0, 0, 1.0)).lerp(g.call(s + "Thigh").origin + Vector3(0, -0.6, 0.5), kneel)
	_limb(sk, s + "Thigh", s + "Calf", s + "Foot", foot.origin, front, 1.0)
	var f: Transform3D = g.call(s + "Foot")
	f.basis = foot.basis
	sk.set_bone_global_pose(_id[s + "Foot"], f)

## Pose du corps qui tombe, d'après ses articulations. L'orientation qu'avait chaque os au départ s'efface en un quart de seconde.
func _lay(sk: Skeleton3D, g: Callable) -> void:
	var inv := sk.global_transform.affine_inverse()
	var q: Array[Vector3] = []
	for v in body.p:
		q.append(inv * v)
	var level := inv.basis.orthonormalized()
	var pelvis := level * body.pelvis
	var chest := level * body.chest
	var head := _turn(chest * _between("Neck", "Head"), q[Chute.H] - q[Chute.N]) * chest
	head = Basis(head.y.normalized(), (1.2 if body.bent == 0 else -1.2) * smoothstep(.1, .9, -body.chest.z.y)) * head      # face au sol, la tête se tourne
	var turns := {"Bip01": pelvis, "Pelvis": pelvis, "Spine": pelvis, "Spine1": Basis(Quaternion(pelvis).slerp(Quaternion(chest), .6)),
		"Spine2": chest, "Neck": chest, "Head": head}
	var root: Transform3D = g.call("Bip01")
	root.origin = (q[Chute.HL] + q[Chute.HR]) * .5
	sk.set_bone_global_pose(_id.Bip01, root)
	for b in turns:
		_orient(sk, g, b, turns[b])
	for i in 2:
		var s := "L" if i == 0 else "R"
		var knee := q[Chute.KL + i]
		var foot := q[Chute.FL + i]
		var axis: Vector3 = (knee - g.call(s + "Thigh").origin).normalized()
		var t := _turn(pelvis * _between(s + "Thigh", s + "Calf"), axis) * pelvis
		var fold := (foot - knee).normalized()      # la cuisse tourne sur elle-même pour plier dans l'axe du genou
		fold -= axis * fold.dot(axis)
		var back := -t.z
		back = (back - axis * back.dot(axis)).normalized()
		t = Basis(axis, back.signed_angle_to(fold, axis) * smoothstep(.15, .5, fold.length())) * t
		_orient(sk, g, s + "Thigh", t)
		_orient(sk, g, s + "Calf", _turn(t * _between(s + "Calf", s + "Foot"), foot - knee) * t)
		var sole := _axes(q[Chute.TL + i] - q[Chute.BL + i], foot - q[Chute.BL + i]) * _axes(body.rest_of(Chute.TL + i, Chute.BL + i), body.rest_of(Chute.FL + i, Chute.BL + i)).inverse()
		_orient(sk, g, s + "Foot", sole)
		_orient(sk, g, s + "Toe0", sole)
		var elbow := q[Chute.EL + i]
		var wrist := q[Chute.AL + i]
		t = _turn(chest * _between(s + "UpperArm", s + "Forearm"), elbow - g.call(s + "UpperArm").origin) * chest
		_orient(sk, g, s + "UpperArm", t)
		t = _turn(t * _between(s + "Forearm", s + "Hand"), wrist - elbow) * t
		_orient(sk, g, s + "Forearm", t)
		_orient(sk, g, s + "Hand", _turn(t * body.rest_of(Chute.GL + i, Chute.AL + i), q[Chute.GL + i] - wrist) * t)

func _between(a: String, b: String) -> Vector3:
	return rest[b].origin - rest[a].origin

## Tourne un os de « turn » par rapport au repos.
func _orient(sk: Skeleton3D, g: Callable, b: String, turn: Basis) -> void:
	var goal: Basis = turn * rest[b].basis
	if not _slack.has(b):
		_slack[b] = Quaternion((goal.inverse() * at[b].basis).orthonormalized())
	var t: Transform3D = g.call(b)
	t.basis = goal * Basis(Quaternion.IDENTITY.slerp(_slack[b], 1.0 - smoothstep(0.0, 0.25, body.age)))
	sk.set_bone_global_pose(_id[b], t)
