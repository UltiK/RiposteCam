class_name Prise
extends RefCounted
## Un agresseur tient quelqu'un devant lui, bras autour du cou, arme contre la tempe. Il se cache derrière sa tête, guette du
## côté où il tient l'arme, puis vise le tireur par-dessus son épaule. Les mains sont placées sur l'autre corps : elles le suivent.

const GAP := .27           # m, du dos de l'un à la poitrine de l'autre
const REACH := .15         # m, dont sa tête se décale quand il guette franchement
const LEAN := .32          # rad, buste penché quand il guette

## Ce qu'il finit par faire. tire : il vise le tireur ; libre : l'otage lui échappe ; rend : il lâche son arme.
const ENDS := ["tire", "libre", "rend"]
const OPENINGS := {"tire": [3, 4], "libre": [1, 2], "rend": [1, 3]}      # fois où il guette avant
const WAIT := [1.4, 3.0]   # s, caché entre deux
const DRAG := .35          # part des fois où il recule entre deux, en entraînant l'otage

signal hinted(last: bool)  # ses intentions commencent à se voir ; last : il va passer à l'acte
signal opened              # il commence à guetter ou à viser
signal aimed               # il vise le tireur et va tirer
signal broke               # l'otage lui échappe
signal gave_up             # il se rend

var look := [1.3, 2.4]     # s, à découvert
var shy := .3              # part des fois où il ne sort que la moitié du visage
var clues := 2             # dernières fois où il se découvre en trahissant ses intentions
var paused := false        # quelqu'un d'autre s'occupe du tireur : il attend, caché, pour en finir
var mood := 0.0            # force des signes, de 0 à 1
var foe: Acteur
var captive: Acteur
var end := "tire"
var openings := 0          # fois où il s'est découvert
var open_at := -1.0        # quand il s'est découvert pour la dernière fois
var peek := 0.0            # où est sa tête : 0 cachée, 1 sortie à sa droite, toujours du côté de l'arme : de l'autre, son bras s'étirerait
var aim := 0.0             # 0 arme contre la tempe, 1 pointée sur le tireur
var peek_to := 0.0
var aim_to := 0.0
var _quick := 4.0          # vivacité, en parts par seconde
var _mood_to := 0.0
var _warned := false
var _low := 0.0            # m, genoux fléchis pour rester caché
var _left := 0             # fois où il guettera encore
var _next := INF           # prochain changement
var _back := 0.0           # m/s, à reculons
var _free := Callable()    # dit si un endroit du sol est libre
var _rng: RandomNumberGenerator
var _then := 0.0           # instant de l'image précédente

func _init(who: Acteur, held_: Acteur, at: Vector3, how: String, rng: RandomNumberGenerator, free := Callable()) -> void:
	foe = who
	captive = held_
	end = how
	_rng = rng
	_free = free
	_left = rng.randi_range(OPENINGS[how][0], OPENINGS[how][1])
	var heading := atan2(-at.x, -at.z)
	captive.stand(Personnage.IDLES[0], at, heading, rng)
	foe.stand(Personnage.IDLES[0], at, heading, rng)
	foe.carry("arme")
	for p in [foe, captive]:
		p.busy = true
		p.acting = true
		p.act_from_now_on(INF)
	foe.pressed = 1
	captive.pressed = -1
	foe.stance = _hold
	captive.stance = _endure
	_low = clampf(tall(foe) - tall(captive) + .02, 0.0, .22)
	_then = Tracker.now()
	_place()

static func tall(p: Acteur) -> float:
	return p._rest("Head").origin.y * p.scale.y

## Il commence à surveiller le tireur.
func begin(t: float) -> void:
	_next = t + _rng.randf_range(WAIT[0], WAIT[1])

## Vrai tant qu'il se découvre assez pour qu'on puisse tirer.
func open() -> bool:
	return peek > .5 and open_at > 0.0

func held() -> bool:
	return foe.stance.is_valid() and captive.stance.is_valid()

## À chaque image. nervous : on vient de lui tirer dessus sans l'arrêter.
func step(t: float, nervous := false) -> void:
	var delta := clampf(t - _then, 0.0, .1)
	_then = t
	peek = move_toward(peek, peek_to, _quick * delta)
	aim = move_toward(aim, aim_to, 3.5 * delta)
	mood = move_toward(mood, _mood_to, 1.6 * delta)
	if not held():
		return
	if nervous and aim_to == 0.0:
		end = "tire"
		_mood_to = 0.0
		_left = 0
		_warned = true
		peek_to = 0.0
		_pull(0.0)
		_next = t + .5
	if t >= _next:
		_advance(t)
	if _back > 0.0:
		var to := captive.position - captive.global_basis.orthonormalized().z * _back * delta
		if _free.is_valid() and _free.call(to - captive.global_basis.orthonormalized().z * .6):
			captive.position = to
		else:
			_pull(0.0)
	_place()

func _advance(t: float) -> void:
	if peek_to != 0.0 and not _warned:      # il se recache, et recule parfois
		peek_to = 0.0
		_next = t + _rng.randf_range(WAIT[0], WAIT[1])
		if _rng.randf() < DRAG:
			_pull(.4)
		return
	_pull(0.0)
	if _left > 0:
		_left -= 1
		if _left < clues:
			_mood_to = 1.0
			hinted.emit(false)
		_quick = _rng.randf_range(3.0, 5.0)
		peek_to = .72 if _rng.randf() < shy else 1.0
		_next = t + _rng.randf_range(look[0], look[1])
		_show(t)
		return
	if paused:
		_next = t + .8
		return
	if not _warned:      # un dernier signe, juste avant
		_warned = true
		_mood_to = 1.0
		_next = t + (.7 if end == "tire" else 1.1)
		if end != "tire":
			peek_to = 1.0
			_show(t)
		hinted.emit(true)
		return
	_next = INF
	match end:
		"tire":
			peek_to = 1.0
			aim_to = 1.0
			_show(t)
			aimed.emit()
		"libre":
			release()
			foe.pressed = 0
			foe.loosen()
			broke.emit()
		"rend":
			release()
			foe.pressed = 0
			foe.surrender(t)
			gave_up.emit()

func _show(t: float) -> void:
	openings += 1
	open_at = t
	opened.emit()

## Marche à reculons, ou s'arrête. Les deux vont du même pas.
func _pull(speed: float) -> void:
	if speed == _back:
		return
	_back = speed
	for p in [foe, captive]:
		p._play(Personnage.BACK if speed > 0.0 else Personnage.IDLES[0], .3)
		if speed > 0.0:
			p.anim.speed_scale = -speed / (Personnage.RUN_SPEED[Personnage.BACK][p._sex] * p.skel.motion_scale * p.scale.x)
			p.anim.seek(0.0)

## L'otage n'est plus tenu.
func release() -> void:
	captive.loosen()

## Il se tient dans le dos de l'autre, et se décale avec sa tête.
func _place() -> void:
	var b := captive.global_basis.orthonormalized()
	foe.rotation.y = captive.rotation.y
	foe.position = captive.position - b.z * GAP - b.x * (REACH * .45 * smoothstep(0.0, 1.0, peek))

## Posture de l'agresseur, demandée par son corps à chaque image.
func _hold(p: Personnage) -> void:
	var out := smoothstep(0.0, 1.0, peek)      # l'arme descend alors sous la mâchoire, pour ne pas lui cacher la vue
	var up := smoothstep(0.0, 1.0, maxf(aim, .55 * mood * out if end == "tire" else 0.0))      # avant de tirer, son canon se tourne déjà vers vous
	var g := p.gestes
	g.drop = _low / p.scale.y
	g.bend = Vector3(.12, 0, LEAN * out)
	g.nod = Vector3(0, 0, -.55 * LEAN * out)
	g.look = p.to_local(p.eye)
	g.look_w = 1.0
	var t := Tracker.now()
	match end:
		"tire":      # menton baissé, regard fixe ; il secoue l'otage
			g.nod.x += .16 * mood
			g.bend += Vector3(.05, .05 * _jerk(t), 0) * mood
		"rend":      # tête basse, il ne regarde presque plus le tireur
			g.nod.x += .10 * mood
			g.look = g.look.lerp(Vector3(-.9 + 1.1 * sin(t * 1.7), .55, 1.2), .85 * mood * smoothstep(-.3, .5, sin(t * 1.1)))
		"libre":      # il surveille l'otage, qui se débat
			g.look = g.look.lerp(p.to_local(captive.chest() + captive.global_basis.z * .5), .8 * mood * smoothstep(-.2, .4, sin(t * 2.3)))
			g.bend.y += .10 * _jerk(t) * mood
	var c := captive.gestes.at
	if c.is_empty() or g.at.is_empty():
		return
	var skin := captive.skel.global_transform
	var b := captive.global_basis.orthonormalized()
	var neck: Vector3 = skin * c.Neck.origin
	var head: Vector3 = skin * c.Head.origin + Vector3(0, .07, 0)
	var r := -b.x      # la droite des deux
	g.hands.L = _put(p, neck + r * .12 + b.z * .155 - b.y * .015, (r - b.z * .35).normalized(), b.y, neck - r * .34 + b.z * .26 - b.y * .02, .55, .5)
	var near := _put(p, head + r * (.27 - .03 * out) + b.z * (-.03 + .12 * out) + b.y * (.01 - .27 * out), (-r + b.z * (.12 - .3 * out) + b.y * .8 * out).normalized(), b.y, head + r * (.55 - .12 * out) - b.y * (.35 + .35 * out) - b.z * .10, 1.0, .5)
	var from := head + r * .27 + b.z * .22 - b.y * .19
	var far := _put(p, from, (p.eye - from).normalized(), b.y, from + r * .25 - b.y * .30 - b.z * .25, 1.0, .25)
	if end == "rend" and mood > 0.0:      # le canon quitte la tempe et s'abaisse
		var down := neck + r * .33 - b.y * .20 + b.z * .16
		near = Personnage._between(near, _put(p, down, (-b.y + b.z * .55 + r * .1).normalized(), (b.z + b.y * .5).normalized(), down + r * .16 + b.y * .06 - b.z * .24, 1.0, .1), .9 * smoothstep(0.0, 1.0, mood))
	g.hands.R = Personnage._between(near, far, up)

## Secousses brusques, espacées, de -1 à 1.
static func _jerk(t: float) -> float:
	return sin(t * 11.0) * pow(maxf(sin(t * 2.6), 0.0), 3.0)

## L'otage : redressé contre l'autre, les deux mains sur l'avant-bras qui le tient.
func _endure(p: Personnage) -> void:
	var g := p.gestes
	g.bend = Vector3(-.10, 0, 0)
	g.nod = Vector3(-.12, 0, 0)
	g.drop = .02
	var t := Tracker.now()
	if end == "libre":      # il se débat
		g.bend += Vector3(.10 * sin(t * 5.1), .26 * sin(t * 6.7), .10 * sin(t * 4.3)) * mood
		g.nod += Vector3(.10 * sin(t * 6.1), .22 * sin(t * 5.3), 0) * mood
	elif end == "tire":
		g.bend.y += .08 * _jerk(t - .03) * mood
		g.nod += Vector3(-.04, 0, .14) * mood      # l'arme lui pousse la tête
	var c := foe.gestes.at
	if c.is_empty() or g.at.is_empty():
		return
	var skin := foe.skel.global_transform
	var b := captive.global_basis.orthonormalized()
	var wrist: Vector3 = skin * c.LHand.origin
	var elbow: Vector3 = skin * c.LForearm.origin
	for s in Gestes.SIDES:
		var x := -1.0 if s == "R" else 1.0
		var on := wrist.lerp(elbow, .12 if s == "R" else .55)
		g.hands[s] = _put(p, on + b.z * .045 - b.y * .09, (b.y + b.x * -.25 * x - b.z * .25).normalized(), (-b.x * x + b.y * .1).normalized(), on - b.y * .35 + b.x * .28 * x, .7, .65)

## Consigne de main, donnée dans le repère du monde.
static func _put(p: Personnage, at: Vector3, f: Vector3, k: Vector3, elbow: Vector3, curl: float, index: float) -> Dictionary:
	var inv := p.skel.global_transform.affine_inverse()
	var turn := inv.basis.orthonormalized()
	var sway: Vector3 = p.gestes.at.Spine2.origin - p.gestes.rest.Spine2.origin      # les consignes suivent déjà le buste
	return {"w": 1.0, "pos": inv * at - sway, "f": turn * f, "k": turn * k, "elbow": inv * elbow - sway, "curl": curl, "index": index}
