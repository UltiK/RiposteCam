class_name Gestes
extends SkeletonModifier3D
## Gestes ajoutés à l'attitude capturée : bras, doigts, regard, chute. Repère du squelette : face vers +Z, droite vers -X.

const SIDES := ["R", "L"]
var hands := {"R": {}, "L": {}}      # consigne : w (poids), pos, f (vers les doigts), k (vers le pouce), curl, index, elbow
var look := Vector3(0, 1.6, 5)       # point regardé
var look_w := 0.0
var fall := 0.0                      # 0 debout, 1 à genoux et affaissé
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
	if look_w > 0.0 and fall == 0.0:
		var h: Transform3D = g.call("Head")
		var fwd: Vector3 = h.basis * (sk.get_bone_global_rest(_id.Head).basis.inverse() * Vector3.BACK)
		var turn := Quaternion(_turn(fwd, look - h.origin))
		h.basis = Basis(Quaternion.IDENTITY.slerp(turn, look_w * 0.85)) * h.basis
		sk.set_bone_global_pose(_id.Head, h)
	var sway: Vector3 = g.call("Spine2").origin - sk.get_bone_global_rest(_id.Spine2).origin
	for s in SIDES:
		var c: Dictionary = hands[s]
		if c.get("w", 0.0) > 0.001:
			_limb(sk, s + "UpperArm", s + "Forearm", s + "Hand", c.pos + sway, c.elbow + sway, c.w)
			var h: Transform3D = g.call(s + "Hand")
			var goal := _axes(c.f, c.k) * (_frame[s] as Basis)
			h.basis = Basis(Quaternion(h.basis.orthonormalized()).slerp(Quaternion(goal.orthonormalized()), c.w))
			sk.set_bone_global_pose(_id[s + "Hand"], h)
			_fingers(sk, s, c)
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

func _fingers(sk: Skeleton3D, s: String, c: Dictionary) -> void:
	var axis := (c.k as Vector3).normalized() * (1.0 if s == "R" else -1.0)
	axis = (axis - (c.f as Vector3).normalized() * axis.dot((c.f as Vector3).normalized())).normalized()
	for i in range(1, 5):
		var amount: float = c.get("index", c.curl) if i == 1 else c.curl
		for j in ["", "1", "2"]:
			var id: int = _id["%sF%d%s" % [s, i, j]]
			var open := sk.get_bone_rest(id).basis.get_rotation_quaternion()
			sk.set_bone_pose_rotation(id, sk.get_bone_pose_rotation(id).slerp(open, c.w))
			var t := sk.get_bone_global_pose(id)
			t.basis = Basis(axis, amount * c.w * (1.25 if j == "" else 1.45)) * t.basis
			sk.set_bone_global_pose(id, t)

func _collapse(sk: Skeleton3D, g: Callable) -> void:
	var feet := {}
	for s in SIDES:
		feet[s] = g.call(s + "Foot")
	var root: Transform3D = g.call("Bip01")
	var e := smoothstep(0.0, 1.0, fall)
	root.origin += Vector3(0, -0.47 * e, -0.10 * e)
	sk.set_bone_global_pose(_id.Bip01, root)
	for s in SIDES:
		var foot: Transform3D = feet[s]
		var knee: Transform3D = g.call(s + "Calf")
		_limb(sk, s + "Thigh", s + "Calf", s + "Foot", foot.origin + Vector3(0, 0.02, -0.28 * e), knee.origin + Vector3(0, 0, 1.0), 1.0)
		var f: Transform3D = g.call(s + "Foot")
		f.basis = Basis(Vector3.RIGHT, 0.9 * e) * foot.basis
		sk.set_bone_global_pose(_id[s + "Foot"], f)
	for b in ["Spine", "Spine1", "Neck", "Head"]:
		var t: Transform3D = g.call(b)
		t.basis = Basis(Vector3.RIGHT, 0.34 * e) * t.basis
		sk.set_bone_global_pose(_id[b], t)
