class_name Gestes
extends SkeletonModifier3D
## Gestes ajoutés à l'attitude capturée : buste, bras, doigts, regard, encaissement, chute.
## Repère du squelette : face vers +Z, droite du personnage vers -X.

const SIDES := ["R", "L"]
var hands := {"R": {}, "L": {}}      # consigne : w (poids), pos, f (vers les doigts), k (vers le pouce), curl, index, elbow
var look := Vector3(0, 1.6, 5)       # point regardé
var look_w := 0.0
var fall := 0.0                      # secondes depuis le début de la chute, 0 si debout
var fall_side := 1.0                 # côté vers lequel le corps roule en fin de chute
var bend := Vector3.ZERO             # inclinaison du buste (avant, vers sa gauche, roulis), en radians
var nod := Vector3.ZERO              # idem pour la tête, en plus du buste
var drop := 0.0                      # fléchissement des genoux, en m
var planted := true                  # pieds fixes au sol ; faux pendant la course
var at := {}                         # poses finales des os utiles, relues par la détection d'impact et les accessoires
var after := Callable()              # appelé quand la pose finale est prête
var _id := {}
var _frame := {}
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
	_ready_bones = true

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
	if fall > 0.0:
		_collapse(sk, g)
	_body(sk, g)
	if look_w > 0.0 and fall == 0.0:
		var h: Transform3D = g.call("Head")
		var fwd: Vector3 = h.basis * (sk.get_bone_global_rest(_id.Head).basis.inverse() * Vector3.BACK)
		var turn := Quaternion(_turn(fwd, look - h.origin))
		h.basis = Basis(Quaternion.IDENTITY.slerp(turn, look_w * 0.85)) * h.basis
		sk.set_bone_global_pose(_id.Head, h)
	# Les mains suivent le buste, sauf pendant la chute où elles cherchent le sol.
	var sway := Vector3.ZERO
	if fall == 0.0:
		sway = g.call("Spine2").origin - sk.get_bone_global_rest(_id.Spine2).origin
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
			_fingers(sk, s, c, 1.0)
	for b in _id:
		if not b.contains("F") or b.ends_with("Forearm") or b.ends_with("Foot"):
			at[b] = g.call(b)
	if after.is_valid():
		after.call()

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
	if drop > 0.0005 and fall == 0.0:
		var root: Transform3D = g.call("Bip01")
		var feet := [g.call("RFoot"), g.call("LFoot")]
		root.origin.y -= drop
		root.origin.x += bend.z * -0.05
		sk.set_bone_global_pose(_id.Bip01, root)
		if planted:
			for i in 2:
				_plant(sk, g, SIDES[i], feet[i])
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
	var knee: Transform3D = g.call(s + "Calf")
	_limb(sk, s + "Thigh", s + "Calf", s + "Foot", foot.origin, knee.origin + Vector3(0, 0, 1.0), 1.0)
	var f: Transform3D = g.call(s + "Foot")
	f.basis = foot.basis
	sk.set_bone_global_pose(_id[s + "Foot"], f)

## Les genoux cèdent (0,45 s), puis le corps bascule vers l'avant jusqu'au sol, de plus en plus vite.
func _collapse(sk: Skeleton3D, g: Callable) -> void:
	var feet := {}
	for s in SIDES:
		feet[s] = g.call(s + "Foot")
	var k := smoothstep(0.0, 0.45, fall)
	var p := clampf((fall - 0.32) / 0.62, 0.0, 1.0)
	p = p * p * (1.6 - 0.6 * p)
	var size := sk.get_bone_global_rest(_id.Bip01).origin.y / 0.895
	var root: Transform3D = g.call("Bip01")
	var kneel := root.origin + Vector3(0, 0, -0.10) * size
	kneel.y = 0.43 * size
	var prone := Vector3(root.origin.x + 0.06 * fall_side, 0.15 * size, root.origin.z + 0.34 * size)
	root.origin = root.origin.lerp(kneel, k).lerp(prone, p)
	root.basis = Basis(Vector3.UP, 0.30 * fall_side * p) * Basis(Vector3.RIGHT, 0.10 * k + 1.40 * p) * Basis(Vector3.UP, 0.22 * fall_side * p) * root.basis
	sk.set_bone_global_pose(_id.Bip01, root)
	for s in SIDES:
		var foot: Transform3D = feet[s]
		foot.origin = foot.origin.lerp(Vector3(foot.origin.x, 0.09, foot.origin.z - 0.30 * size), k)
		foot.origin.z -= 0.08 * p
		foot.basis = Basis(Vector3.RIGHT, 0.95 * k + 0.35 * p) * foot.basis
		var hip: Transform3D = g.call(s + "Thigh")
		_limb(sk, s + "Thigh", s + "Calf", s + "Foot", foot.origin, hip.origin + Vector3(0, -0.6, 0.5).lerp(Vector3(0, -1, 0.1), p), 1.0)
		var f: Transform3D = g.call(s + "Foot")
		f.basis = foot.basis
		sk.set_bone_global_pose(_id[s + "Foot"], f)
	# Buste affaissé à genoux, presque droit une fois au sol, tête tournée sur le côté.
	bend = Vector3(0.55 * k * (1.0 - p), 0, 0)
	nod = Vector3(0.45 * k * (1.0 - p) - 0.25 * p, 0, -1.0 * fall_side * p)
