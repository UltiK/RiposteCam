class_name Acteur
extends Passant
## Quelqu'un d'une scène continue : un passant qui peut à tout moment se tourner vers quelqu'un et faire un geste, puis reprendre sa route,
## ou s'enfuir sans rien lâcher. Rien ne distingue d'avance celui qui sortira une arme.

const TURN := 5.0          # rad/s
const FADE := .4           # s, le temps que les mains et le buste reviennent à l'attitude de marche
var nimble := false        # pas vifs et précis : il sort d'un abri ou y retourne
var busy := false          # tenu par un événement : il ne vit plus sa vie de passant
var steady := false        # rien ne l'effraie : il est du métier
var until := INF           # instant où il repartira s'il attend
var facing := Vector3.INF  # point vers lequel il se tourne une fois arrivé
var foe: Acteur            # celui à qui il s'en prend ; nul : le tireur
var you := Vector3(0, 1.6, 0)      # œil du tireur
var _act_from := INF       # au plus tôt, début du geste
var _pivots := false
var _freed := INF          # instant où il a cessé son geste
var _then_hands := {}      # posture à cet instant
var _then_bend := Vector3.ZERO
var _then_look := 0.0

func _appear(at: Vector3, heading: float, clip: String, rng: RandomNumberGenerator) -> void:
	super(at, heading, clip, rng)
	busy = false
	steady = false
	nimble = false
	until = INF
	facing = Vector3.INF
	foe = null
	eye = you
	_freed = INF

func leave() -> void:
	super()
	busy = false

## Il est arrivé là où il allait, ou n'allait nulle part.
func settled() -> bool:
	return _route.is_empty()

## Garde à la main, le long du corps, ce qu'il tient déjà ; une arme longue, en travers du ventre.
func carry(what: String) -> void:
	item = what
	held[what].visible = true
	gestes.hands = {"R": {"w": 0.0, "grip": 1.0, "curl": 1.0, "index": .4}, "L": {}}
	if what == "arme" and long():
		gestes.hands = {"R": _grip("R", _slung("R")), "L": _grip("L", _slung("L"))}

## Se tourne vers le tireur, ou vers « who », et fait son geste après « delay » secondes.
func act(what: String, hesitate := false, delay := 0.0, who: Acteur = null) -> void:
	drawn = item == what and held.has(what) and held[what].visible
	for o in held:
		held[o].visible = held[o].visible and o == what
	item = what
	hesitates = hesitate
	pause = _rng.randf_range(.9, 2.0) if hesitate else 0.0
	foe = who
	acting = true
	act_at = INF
	_act_from = Tracker.now() + delay
	_route.clear()
	_pivots = false
	_freed = INF
	velocity = 0.0
	if drawn and what == "arme" and long():
		_blend()
	if _clip not in IDLES and _clip not in GAITS:
		_play(IDLES[0], .4)

## Instant à partir duquel il peut commencer son geste.
func act_from_now_on(at: float) -> void:
	act_at = INF
	_act_from = at

## Terré jusque-là, il se redresse et sort une arme.
func spring() -> void:
	act("arme")
	_blend()

## Arme en main, canon vers le sol, tourné vers « to » : il surveille sans menacer personne.
func guard(to: Vector3) -> void:
	act("arme")
	act_from_now_on(INF)
	facing = to
	_blend()
	stance = _watch_over

func _watch_over(p: Personnage) -> void:
	var g := p.gestes
	g.bend = Vector3(.10, 0, 0)
	g.drop = .03 * _k
	g.look = Vector3(2.4 * sin(Tracker.now() * 1.3), 1.5, 3)
	g.look_w = .8
	g.hands.R = {"w": 1.0, "pos": Vector3(-.05, 1.13, .33) * _k, "f": Vector3(.05, -.72, .7).normalized(), "k": Vector3(.05, .7, .72).normalized(),
		"elbow": Vector3(-.42, .98, .0) * _k, "curl": 1.0, "index": .1}
	g.hands.L = {"w": 1.0, "pos": Vector3(.035, 1.10, .32) * _k, "f": Vector3(-.42, -.66, .7).normalized(), "k": Vector3(.1, .7, .72).normalized(),
		"elbow": Vector3(.42, .98, .0) * _k, "curl": .85, "index": .85}

## Cesse son geste et s'en va par ce chemin ; then : attitude à l'arrivée, vide s'il quitte la scène.
func go(path: Array[Vector3], then := "", gait := "walk_neutral_01", factor := 1.0) -> void:
	_let_go()
	_route = path
	_then = then
	_pace(gait, factor, .35)

## S'enfuit en courant sans rien lâcher.
func flee(path: Array[Vector3], gait := JOG, factor := 1.3) -> void:
	var grip: bool = held.has(item) and held[item].visible
	_let_go()
	if grip:
		carry(item)
	_afraid = true
	go(path, "", gait, factor)

## Déjà terré, accroupi, mains sur la tête.
func cower(at: Vector3, heading: float, rng: RandomNumberGenerator) -> void:
	_appear(at, heading, HIDING, rng)
	_panic()
	_play(HIDING, 0.0)
	anim.seek(rng.randf() * anim.current_animation_length, true)

## Arrive en courant, affolé, par ce chemin ; hides : il s'accroupit au bout, sinon il quitte la scène.
func burst_in(path: Array[Vector3], hides: bool, rng: RandomNumberGenerator) -> void:
	walk(JOG, path, HIDING if hides else "", rng)
	_panic()
	hurry(1.25 * speed)

func _panic() -> void:
	fear_at = Tracker.now() - 2.0
	_afraid = true

## Quelques pas rapides, arme en main, d'un abri à découvert ou l'inverse.
func slip(to: Vector3) -> void:
	var path: Array[Vector3] = [to]
	_let_go()
	carry(item)
	nimble = true
	go(path, IDLES[0], JOG)

func _steer(delta: float, scared: bool) -> void:
	if not nimble or _route.size() != 1:
		super(delta, scared)
		return
	var to := _route[0] - position
	var far := Vector2(to.x, to.z).length()
	var turn := angle_difference(rotation.y, atan2(to.x, to.z))
	rotation.y += clampf(turn * 12.0, -9.0, 9.0) * delta
	going = move_toward(going, minf(_top, sqrt(12.0 * far)) * clampf(1.4 - absf(turn), 0.0, 1.0), 9.0 * delta)
	if far < .1 or (far < .4 and absf(turn) > 1.6):
		_route.clear()
		going = 0.0
		_play(_then, .25)

## Allure plus vive que celle de l'animation d'origine.
func hurry(factor: float) -> void:
	_top = _own * factor
	going = _top

## Parle en s'agitant.
func argue() -> void:
	_play(TALKING, .4)
	anim.seek(_rng.randf() * 3.0)
	anim.speed_scale = _rng.randf_range(1.25, 1.5)

func _let_go() -> void:
	if not acting:
		return
	loosen()
	pressed = 0
	acting = false
	act_at = INF
	skel.set_process_internal(false)
	_freed = Tracker.now()
	_then_hands = gestes.hands.duplicate(true)
	_then_bend = gestes.bend
	_then_look = gestes.look_w

func scare(at: float, path: Array[Vector3]) -> void:
	_let_go()
	super(at, path)

func _process(delta: float) -> void:
	if stance.is_valid():
		eye = you
		if facing != Vector3.INF and not down():
			rotation.y += clampf(angle_difference(rotation.y, atan2(facing.x - position.x, facing.z - position.z)) * 4.0, -3.0, 3.0) * delta
	elif acting and not down():
		_face(delta)
	elif facing != Vector3.INF and settled() and fear_at == INF and not down():
		rotation.y += clampf(angle_difference(rotation.y, atan2(facing.x - position.x, facing.z - position.z)) * 3.0, -2.5, 2.5) * delta
	super(delta)
	if _freed < INF and not down():
		_relax()

## Se tourne vers sa cible en piétinant ; le geste part quand il lui fait presque face.
func _face(delta: float) -> void:
	if foe:
		eye = foe.position + Vector3(0, 1.45, 0)
		goal = foe.position
	else:
		eye = you
		goal = Vector3.ZERO
	var now := Tracker.now()
	if velocity > 0.0 or quit_at < INF:
		return
	var turn := angle_difference(rotation.y, atan2(eye.x - position.x, eye.z - position.z))
	rotation.y += clampf(turn * 7.0, -TURN, TURN) * delta
	if act_at == INF and now >= _act_from and absf(turn) < .8:
		act_at = now
	if absf(turn) > .5 and not _pivots:
		_pivots = true
		_pace("walk_neutral_01", 1.0, .2)
	elif absf(turn) < .25 and (_pivots or _clip in GAITS):
		_pivots = false
		_play(IDLES[0], .3)

## Mains, buste et regard reviennent peu à peu à l'attitude de marche.
func _relax() -> void:
	var u := smoothstep(0.0, FADE, Tracker.now() - _freed)
	for s in _then_hands:
		if _then_hands[s].has("pos"):
			gestes.hands[s] = _then_hands[s].duplicate()
			gestes.hands[s].w = _then_hands[s].w * (1.0 - u)
	gestes.bend += _then_bend * (1.0 - u)
	gestes.look_w = _then_look * (1.0 - u)
	if u >= 1.0:
		_freed = INF
		if held.has(item) and held[item].visible:
			carry(item)
		else:
			gestes.hands = {"R": {}, "L": {}}
