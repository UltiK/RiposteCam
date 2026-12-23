class_name Chute
extends RefCounted
## Corps qui tombe : ses articulations sont des points pesants, reliés par des distances, avec les limites du squelette et le sol.
## Rien n'est joué d'avance : posture, élan et poussée de départ décident de la chute. Repère du monde, sol à y = 0.

const DT := 1.0 / 120.0
const PASSES := 8          # corrections par pas
const REST := 2.6          # s, au-delà le corps ne bouge plus
const GRIP := .8           # frottement au sol
const GLIDE := .1          # celui des mains, puis des genoux et des pieds : bras et jambes ne portent plus le corps
const CALM := .025         # part des mouvements désordonnés perdue à chaque pas
const RISE := .4           # m/s, vitesse à laquelle une partie du corps peut encore monter
const SLACK := 14.0        # m/s², tendance des jambes à s'allonger une fois relâchées
const CLUTCH := .8         # s, durée pendant laquelle la main tient encore la blessure
enum {HL, HR, W, PF, PB, SL, SR, N, CF, CB, H, EL, ER, AL, AR, GL, GR, KL, KR, FL, FR, BL, BR, TL, TR}
## Os porteur, écart au repos (vers sa gauche, haut, avant), rayon, masse. L'épaisseur du tronc est mesurée sur chaque personnage.
const POINTS := [["LThigh", Vector3.ZERO, .10, 5.0], ["RThigh", Vector3.ZERO, .10, 5.0], ["Spine1", Vector3.ZERO, .09, 6.0],
	["Pelvis", Vector3(0, .06, 0), .03, 2.0], ["Pelvis", Vector3(0, .02, 0), .03, 2.0],
	["LUpperArm", Vector3.ZERO, .085, 4.0], ["RUpperArm", Vector3.ZERO, .085, 4.0], ["Neck", Vector3.ZERO, .07, 3.0],
	["Spine2", Vector3.ZERO, .03, 4.0], ["Spine2", Vector3(0, .05, 0), .03, 4.0], ["Head", Vector3(0, .10, .02), .105, 5.0],
	["LForearm", Vector3.ZERO, .05, 2.0], ["RForearm", Vector3.ZERO, .05, 2.0], ["LHand", Vector3.ZERO, .04, 1.2], ["RHand", Vector3.ZERO, .04, 1.2],
	["LHand", Vector3(.075, -.13, .02), .03, .4], ["RHand", Vector3(-.075, -.13, .02), .03, .4],
	["LCalf", Vector3.ZERO, .065, 5.0], ["RCalf", Vector3.ZERO, .065, 5.0], ["LFoot", Vector3.ZERO, .05, 2.0], ["RFoot", Vector3.ZERO, .05, 2.0],
	["LFoot", Vector3(-.005, -.06, -.035), .042, 1.0], ["RFoot", Vector3(.005, -.06, -.035), .042, 1.0],
	["LToe0", Vector3(.01, .043, .04), .045, .8], ["RToe0", Vector3(-.01, .043, .04), .045, .8]]
const PELVIS := [HL, HR, W, PF, PB]
const CHEST := [SL, SR, W, N, CF, CB]
const LIMBS := [[SL, EL], [EL, AL], [AL, GL], [SR, ER], [ER, AR], [AR, GR], [HL, KL], [KL, FL], [FL, BL], [FL, TL], [BL, TL],
	[HR, KR], [KR, FR], [FR, BR], [FR, TR], [BR, TR], [N, H]]
## Distances bornées, en m pour une taille de 1,82 m : les membres ne se replient pas trop et ne traversent pas le corps.
const BOUNDS := [[KL, TL, .43, .57], [KR, TR, .43, .57], [EL, GL, .30, .5], [ER, GR, .30, .5], [HL, FL, .30, 9.0], [HR, FR, .30, 9.0],
	[SL, AL, .18, .535], [SR, AR, .18, .535], [KL, KR, .15, 9.0], [FL, FR, .14, 9.0], [KL, FR, .14, 9.0], [KR, FL, .14, 9.0], [TL, TR, .12, 9.0],
	[AL, W, .20, 9.0], [AR, W, .20, 9.0], [EL, W, .22, 9.0], [ER, W, .22, 9.0], [AL, CF, .08, 9.0], [AR, CF, .08, 9.0],
	[EL, CB, .20, 9.0], [ER, CB, .20, 9.0], [AL, CB, .20, 9.0], [AR, CB, .20, 9.0], [AL, AR, .10, 9.0], [EL, ER, .16, 9.0],
	[AL, H, .16, 9.0], [AR, H, .16, 9.0]]
## Écarts que les muscles tiennent encore au début de la chute.
const MUSCLES := [[HL, FL], [HR, FR], [W, KL], [W, KR], [PF, CF], [CF, H], [SL, AL], [SR, AR], [CF, EL], [CF, ER]]

var age := 0.0
var pelvis := Basis.IDENTITY       # rotations par rapport au repos
var chest := Basis.IDENTITY
var p := PackedVector3Array()
var tone := 0.0                    # tenue des muscles au départ, 0 = aucune
var fade := 0.2                    # s, temps que mettent les muscles à lâcher
var bent := 0                      # jambe qui reste un peu pliée : 0 gauche, 1 droite
var near := 0.0                    # m, distance de l'origine en deçà de laquelle le corps ne glisse pas
var _clutched := {}                # main -> endroit de la blessure qu'elle tient, par rapport à la taille, au repos
var _rest := PackedVector3Array()
var _carried: Array = []           # endroit de chaque point dans le repère de son os
var _q := PackedVector3Array()
var _v := PackedVector3Array()
var _load := PackedFloat32Array()  # poussée du sol pendant le pas
var _w := PackedFloat32Array()
var _r := PackedFloat32Array()
var _a := PackedInt32Array()
var _b := PackedInt32Array()
var _lo := PackedFloat32Array()
var _hi := PackedFloat32Array()
var _kept := PackedFloat32Array()
var _pelvis_rest: Basis
var _chest_rest: Basis
var _late := 0.0
var _scale := 1.0

## rest : poses au repos des os, par nom ; size : taille par rapport au personnage de référence ;
## trunk : avant et arrière du bassin, puis du thorax, au repos ; scale : échelle du personnage dans la scène.
func _init(rest: Dictionary, size: float, trunk: Array, scale: float) -> void:
	_scale = scale
	for i in POINTS.size():
		var d: Array = POINTS[i]
		var bone: Transform3D = rest[d[0]]
		var at: Vector3 = bone.origin + d[1] * size
		_r.append(d[2] * size)
		_w.append(1.0 / d[3])
		var k := [PF, PB, CF, CB].find(i)
		if k >= 0:
			at.z = trunk[k] + _r[i] * (-1.0 if k % 2 == 0 else 1.0)
		_rest.append(at)
		_carried.append(bone.affine_inverse() * at)
	for part in [PELVIS, CHEST]:
		for i in part.size():
			for j in i:
				_link(part[j], part[i])
	for l in LIMBS:
		_link(l[0], l[1])
	for l in BOUNDS:
		_link(l[0], l[1], l[2] * size, l[3] * size)
	_pelvis_rest = _frame(_rest, HL, HR, 1.0).inverse()
	_chest_rest = _frame(_rest, SL, SR, -1.0).inverse()
	for i in _rest.size():
		_rest[i] *= scale
		_r[i] *= scale
	for l in _lo.size():
		_lo[l] *= scale
		_hi[l] *= scale

func _link(i: int, j: int, lo := -1.0, hi := -1.0) -> void:
	var far := _rest[i].distance_to(_rest[j])
	_a.append(i)
	_b.append(j)
	_lo.append(far if lo < 0.0 else lo)
	_hi.append(far if hi < 0.0 else hi)

## Part de la posture affichée et de son mouvement : poses des os et place du personnage, maintenant et « gap » secondes plus tôt.
func start(now: Dictionary, place: Transform3D, before: Dictionary, place_before: Transform3D, gap: float) -> void:
	for i in POINTS.size():
		var b: String = POINTS[i][0]
		p.append(place * ((now[b] as Transform3D) * (_carried[i] as Vector3)))
		_v.append(((p[i] - place_before * ((before[b] as Transform3D) * (_carried[i] as Vector3))) / gap).limit_length(9.0))
	_q = p.duplicate()
	_load.resize(p.size())
	for m in MUSCLES:
		_kept.append(p[m[0]].distance_to(p[m[1]]))
	_turns()

## Écart au repos du second point vers le premier.
func rest_of(i: int, from: int) -> Vector3:
	return _rest[i] - _rest[from]

## Une main, ou les deux, tient la blessure au début de la chute. at : endroit touché, au repos.
func clutch(at: Vector3, both: bool) -> void:
	for i in ([GL, GR] if both else [GL]):
		_clutched[i] = (at + Vector3(.03 if i == GL else -.03, 0, .035)) * _scale - _rest[W]

## Ajoute une vitesse à quelques points.
func push(points: Array, speed: Vector3) -> void:
	for i in points:
		_v[i] += speed

func advance(delta: float) -> void:
	_late += delta
	while _late >= DT:
		_late -= DT
		age += DT
		if age < REST:
			_step()

func _step() -> void:
	if age < CLUTCH:
		_hold_wound()
	_brake()
	_stretch()
	var before := _energy()
	for i in p.size():
		_v[i].y -= 9.81 * DT
		_q[i] = p[i]
		p[i] += _v[i] * DT
		_load[i] = 0.0
	var hold := 1.0 - pow(1.0 - tone * exp(-age / fade), 1.0 / PASSES)
	for k in PASSES:
		if hold > 0.001:
			for m in MUSCLES.size():
				_pair(MUSCLES[m][0], MUSCLES[m][1], _kept[m], hold)
		for l in _a.size():
			var i := _a[l]
			var j := _b[l]
			var d := p[j] - p[i]
			var far := d.length()
			var goal := clampf(far, _lo[l], _hi[l])
			if goal != far:
				d *= (far - goal) / (far * (_w[i] + _w[j]))
				p[i] += d * _w[i]
				p[j] -= d * _w[j]
		_turns()
		_spine()
		_neck()
		for s in 2:
			_hip(s)
			_knee(s)
		for i in p.size():
			var deep := _r[i] - p[i].y
			if deep > 0.0:
				p[i].y += deep
				_load[i] += deep
	for i in p.size():
		if _load[i] > 0.0:
			var slip := Vector3(p[i].x - _q[i].x, 0, p[i].z - _q[i].z)
			var grip := GRIP if i < AL or (i >= KL and age < .5) else GLIDE
			p[i] -= slip * minf(1.0, grip * _load[i] / maxf(slip.length(), 1e-6))
		_v[i] = (p[i] - _q[i]) / DT
	_calm()
	# Les corrections ne doivent rien ajouter au mouvement, et un corps sans force ne se relève pas, même lancé.
	var moving := _energy() - _height()
	var allowed := maxf(before - _height(), 0.0)
	var k := sqrt(allowed / moving) if moving > allowed else 1.0
	for i in p.size():
		_v[i] *= k
		if age > .25:
			_v[i].y = minf(_v[i].y, RISE)

## Énergie de hauteur, puis totale, en J pour les masses de POINTS.
func _height() -> float:
	var e := 0.0
	for i in p.size():
		e += p[i].y / _w[i]
	return e * 9.81

func _energy() -> float:
	var e := 0.0
	for i in p.size():
		e += _v[i].length_squared() / _w[i]
	return e * .5 + _height()

func _pair(i: int, j: int, goal: float, part: float) -> void:
	var d := p[j] - p[i]
	var far := maxf(d.length(), 1e-4)
	d *= part * (far - goal) / (far * (_w[i] + _w[j]))
	p[i] += d * _w[i]
	p[j] -= d * _w[j]

## Repère d'une partie du tronc : x vers sa gauche, y vers le haut, z vers l'avant.
static func _frame(at: PackedVector3Array, left: int, right: int, up: float) -> Basis:
	var x := (at[left] - at[right]).normalized()
	var z := x.cross((at[W] - (at[left] + at[right]) * .5) * up).normalized()
	return Basis(x, z.cross(x), z)

func _turns() -> void:
	pelvis = _frame(p, HL, HR, 1.0) * _pelvis_rest
	chest = _frame(p, SL, SR, -1.0) * _chest_rest

## Le tronc plie vers l'avant, peu vers l'arrière et les côtés, et se tord peu.
func _spine() -> void:
	var rel := pelvis.inverse() * chest
	var up := rel.y
	var side := clampf(asin(clampf(up.x, -1, 1)), -.42, .42)
	var bow := clampf(atan2(up.z, up.y), -.22, .95)
	var twist := (Quaternion(Vector3.UP, up).inverse() * rel.get_rotation_quaternion())
	var turn := clampf(2.0 * atan2(twist.y, twist.w), -.5, .5)
	var goal := Quaternion(Vector3.UP, Vector3(sin(side), cos(side) * cos(bow), cos(side) * sin(bow))) * Quaternion(Vector3.UP, turn)
	var fix := (pelvis * Basis(goal) * chest.inverse()).get_rotation_quaternion()
	if fix.get_angle() < .01:
		return
	var half := Quaternion.IDENTITY.slerp(fix, .5)
	for i in CHEST:
		p[i] = p[W] + half * (p[i] - p[W])
	for i in PELVIS:
		p[i] = p[W] + half.inverse() * (p[i] - p[W])

func _neck() -> void:
	var d := p[H] - p[N]
	var axis := chest * (_rest[H] - _rest[N])
	var over := d.angle_to(axis) - .7
	if over > 0.0:
		var fix := d.rotated(d.cross(axis).normalized(), over) - d
		p[H] += fix * .7
		p[N] -= fix * .3

## La cuisse se lève vers l'avant, à peine vers l'arrière, et s'écarte un peu.
func _hip(s: int) -> void:
	var out := 1.0 - 2.0 * s
	var d := p[KL + s] - p[HL + s]
	var t := pelvis.inverse() * d.normalized()
	var lift := atan2(t.z, -t.y)
	var open := asin(clampf(t.x * out, -1, 1))
	var lift2 := clampf(lift, -.3, 2.1)
	var open2 := clampf(open, -.4, 1.0)
	if lift != lift2 or open != open2:
		var fix := pelvis * Vector3(out * sin(open2), -cos(open2) * cos(lift2), cos(open2) * sin(lift2)) * d.length() - d
		p[KL + s] += fix * .5
		p[HL + s] -= fix * .5

## Le genou plie du bon côté : vers l'avant de la cuisse, à 45° près.
func _knee(s: int) -> void:
	var hip := p[HL + s]
	var axis := (p[FL + s] - hip).normalized()
	var down := -pelvis.y
	var sum := down + axis
	var share := 1.0 + down.dot(axis)
	if share < .05:
		return
	var front := pelvis.z - sum * (pelvis.z.dot(axis) / share)
	var knee := p[KL + s] - hip
	var e := knee - axis * knee.dot(axis)
	var far := maxf(e.length(), .012)
	var along := e.dot(front)
	if along >= .7 * far:
		return
	var aside := e - front * along
	aside = aside.normalized() if aside.length() > 1e-4 else Vector3.ZERO
	var fix := (front * .7 + aside * .714) * far - e
	p[KL + s] += fix * .5
	p[HL + s] -= fix * .25
	p[FL + s] -= fix * .25

func _hold_wound() -> void:
	for i in _clutched:
		var goal := p[W] + chest * (_clutched[i] as Vector3)
		_v[i] += ((goal - p[i]) * 120.0 + (_v[W] - _v[i]) * 12.0) * DT

## Une fois le tronc à terre, les jambes repliées ou en l'air s'allongent en prenant appui sur lui.
func _stretch() -> void:
	var away := Vector3(-chest.y.x, 0, -chest.y.z) * SLACK * smoothstep(.35, .8, age) * DT
	for s in 2:
		var high := maxf(maxf(p[KL + s].y, p[FL + s].y), p[HL + s].y - .08) - (.22 if s == bent else .12)
		var f := away * clampf(high / .15, 0.0, 1.0)
		_v[KL + s] += f
		_v[FL + s] += f
		for i in CHEST:
			_v[i] -= f * .28      # masses : une jambe 7 kg, le thorax 25 kg

## Le corps s'arrête avant d'arriver sur le tireur.
func _brake() -> void:
	var c := (p[HL] + p[HR]) * .5
	var away := Vector3(c.x, 0, c.z)
	var v := (_v[HL] + _v[HR]) * .5
	var toward := -v.dot(away.normalized())
	var left := away.length() - near
	if toward > .2 and toward * toward > 6.0 * left:
		var slow := away.normalized() * minf(toward * toward / (2.0 * maxf(left, .05)) * DT, toward)
		for i in _v.size():
			_v[i] += slow

## Calme les mouvements désordonnés sans toucher au mouvement d'ensemble (translation et rotation).
func _calm() -> void:
	var total := 0.0
	var c := Vector3.ZERO
	var m := Vector3.ZERO
	for i in p.size():
		total += 1.0 / _w[i]
		c += p[i] / _w[i]
		m += _v[i] / _w[i]
	c /= total
	m /= total
	var spin := Vector3.ZERO
	var xx := 0.0
	var yy := 0.0
	var zz := 0.0
	var xy := 0.0
	var xz := 0.0
	var yz := 0.0
	for i in p.size():
		var r := p[i] - c
		var k := 1.0 / _w[i]
		spin += r.cross(_v[i]) * k
		xx += r.x * r.x * k
		yy += r.y * r.y * k
		zz += r.z * r.z * k
		xy += r.x * r.y * k
		xz += r.x * r.z * k
		yz += r.y * r.z * k
	var turn := Basis(Vector3(yy + zz, -xy, -xz), Vector3(-xy, xx + zz, -yz), Vector3(-xz, -yz, xx + yy)).inverse() * spin
	for i in p.size():
		_v[i] = _v[i].lerp(m + turn.cross(p[i] - c), CALM)
