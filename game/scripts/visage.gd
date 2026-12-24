class_name Visage
extends RefCounted
## Vie du visage : clignements, regard, sourcils, bouche qui suit la voix. Les os du visage se règlent par rapport au repos.
## Repère : face vers +Z, haut +Y, gauche du personnage +X ; décalages en mètres.

## Par humeur : sourcils intérieurs et extérieurs (rapprochement, montée), ouverture des yeux (1 normale), bouche ouverte, coins des lèvres.
const MOODS := {
	"calme": {"in": Vector2(0, 0), "out": 0.0, "lids": 1.0, "jaw": 0.0, "corner": Vector2(0, 0), "lip": 0.0, "blink": 4.2},
	"menace": {"in": Vector2(.0032, -.0050), "out": .0005, "lids": .86, "jaw": .02, "corner": Vector2(.001, -.0025), "lip": .0014, "blink": 6.0},
	"peur": {"in": Vector2(.0024, .0058), "out": -.0012, "lids": 1.22, "jaw": .20, "corner": Vector2(-.0022, -.0040), "lip": .0, "blink": 1.9},
	"mort": {"in": Vector2(0, 0), "out": 0.0, "lids": .22, "jaw": .24, "corner": Vector2(0, -.001), "lip": 0.0, "blink": INF},
}
const OPEN := 13.0          # degrés, mâchoire grande ouverte
const CLOSED := 36.0        # degrés que parcourt la paupière du haut autour de l'œil
const REACH := 26.0         # degrés, l'œil ne tourne pas plus
const EASE := 7.0           # par seconde : l'expression change en une fraction de seconde
const RATE := 30.0          # valeurs par seconde dans les enveloppes des voix
static var _envelopes := {}

var mood := "calme"
var target := Vector3.INF   # point regardé, dans le repère du squelette ; sinon droit devant
var _now := {}
var _id := {}
var _rest := {}
var _head := Transform3D.IDENTITY
var _rng := RandomNumberGenerator.new()
var _blink_at := 0.0
var _dart := Vector2.ZERO   # petits sauts du regard, en degrés
var _dart_at := 0.0
var _last := -INF
var _voice := PackedByteArray()
var _said_at := -INF

func _init(sk: Skeleton3D, which: int) -> void:
	_rng.seed = which
	for b in ["Head", "MJaw", "REye", "LEye", "REyeBlinkTop", "LEyeBlinkTop", "REyeBlinkBottom", "LEyeBlinkBottom", "RInnerEyebrow", "LInnerEyebrow",
			"MMiddleEyebrow", "ROuterEyebrow", "LOuterEyebrow", "RMouthCorner", "LMouthCorner", "MUpperLip", "RUpperlip", "LUpperlip"]:
		var i := sk.find_bone("Bip01 " + b)
		_id[b] = i
		_rest[b] = sk.get_bone_global_rest(i)
	_head = _rest.Head
	_now = MOODS.calme.duplicate()

## Parle : « file » est le chemin de la voix sous assets/sons ; la bouche suit son volume.
func say(file: String, t: float) -> void:
	if _envelopes.is_empty():
		_envelopes = JSON.parse_string(FileAccess.get_file_as_string("res://assets/sons/bouches.json"))
	_voice = Marshalls.base64_to_raw(_envelopes.get(file, ""))
	_said_at = t

func hush() -> void:
	_said_at = -INF

func _speech(t: float) -> float:
	var k := (t - _said_at) * RATE
	if k < 0.0 or k >= _voice.size() - 1:
		return 0.0
	return lerpf(_voice[int(k)], _voice[int(k) + 1], fposmod(k, 1.0)) / 255.0

func _shift(sk: Skeleton3D, b: String, by: Vector3, turn := Basis.IDENTITY) -> void:
	var i: int = _id[b]
	var up := sk.get_bone_parent(i)
	var frame := sk.get_bone_global_rest(up)
	var goal: Transform3D = _rest[b]
	goal = Transform3D(turn * goal.basis, goal.origin + by)
	var local := frame.affine_inverse() * goal
	sk.set_bone_pose_position(i, local.origin)
	sk.set_bone_pose_rotation(i, local.basis.get_rotation_quaternion())

## À appeler une fois la tête posée.
func apply(sk: Skeleton3D, t: float) -> void:
	var dt := clampf(t - _last, 0.0, .1) if _last > -INF else 10.0
	_last = t
	var m: Dictionary = MOODS[mood]
	var u := 1.0 - exp(-EASE * dt)
	for k in ["in", "out", "lids", "jaw", "corner", "lip"]:
		_now[k] = lerp(_now[k], m[k], u)
	if t > _blink_at + .3:
		_blink_at = t + (INF if m.blink == INF else _rng.randf_range(.4, 1.6) * m.blink)
	var age := t - _blink_at
	var shut := smoothstep(0.0, .06, age) * (1.0 - smoothstep(.09, .22, age))
	if t > _dart_at:
		_dart_at = t + _rng.randf_range(.3, 1.8) * (.5 if mood == "peur" else 1.0)
		var wide := 5.0 if mood == "peur" else (1.0 if mood == "menace" else 2.5)
		_dart = Vector2(_rng.randf_range(-wide, wide), _rng.randf_range(-wide, wide) * .4)
	if mood == "mort":
		_dart = Vector2(0, 8)
	var head := sk.get_bone_global_pose(_id.Head)
	var back := _head * head.affine_inverse()      # du corps tel qu'il est posé vers la tête au repos
	var talk := _speech(t)
	var gape: float = clampf(_now.jaw + .85 * talk, 0.0, 1.0)
	for s in ["R", "L"]:
		var x := -1.0 if s == "R" else 1.0
		var eye: Vector3 = _rest[s + "Eye"].origin
		var way := Vector3.BACK
		if target != Vector3.INF and mood != "mort":
			way = (back * target - eye).normalized()
		var yaw := clampf(rad_to_deg(atan2(way.x, way.z)) + _dart.x, -REACH, REACH)
		var pitch := clampf(rad_to_deg(asin(clampf(way.y, -1.0, 1.0))) + _dart.y, -REACH * .6, REACH * .6)
		var turn := Basis(Vector3.UP, deg_to_rad(yaw)) * Basis(Vector3.RIGHT, -deg_to_rad(pitch))
		_shift(sk, s + "Eye", Vector3.ZERO, turn)
		# Les paupières glissent sur l'œil et suivent un peu le regard.
		var open: float = _now.lids * (1.0 - shut)
		for lid in [["EyeBlinkTop", CLOSED * (1.0 - open) - pitch * .45], ["EyeBlinkBottom", -5.0 * (1.0 - open) - pitch * .15]]:
			var from: Vector3 = _rest[s + lid[0]].origin - eye
			_shift(sk, s + lid[0], Basis(Vector3.RIGHT, deg_to_rad(lid[1])) * from - from)
		_shift(sk, s + "InnerEyebrow", Vector3(-x * _now["in"].x, _now["in"].y + .0015 * talk, 0))
		_shift(sk, s + "OuterEyebrow", Vector3(0, _now.out, 0))
		_shift(sk, s + "MouthCorner", Vector3(x * _now.corner.x, _now.corner.y - .003 * gape, 0))
		_shift(sk, s + "Upperlip", Vector3(0, _now.lip + .0015 * talk, 0))
	_shift(sk, "MMiddleEyebrow", Vector3(0, _now["in"].y * .7, 0))
	_shift(sk, "MUpperLip", Vector3(0, _now.lip * .5 + .0015 * talk, 0))
	_shift(sk, "MJaw", Vector3.ZERO, Basis(Vector3.RIGHT, deg_to_rad(OPEN * gape)))
