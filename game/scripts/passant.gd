class_name Passant
extends Personnage
## Un passant : il marche, attend, téléphone ou discute. Aux détonations, il sursaute, puis s'accroupit ou s'enfuit.
## Comme il reste loin du tireur, sa pose n'est calculée que 30 fois par seconde à l'arrêt, 60 en mouvement.

## m/s, vitesse d'origine des allures capturées : à cette vitesse, les pieds ne glissent pas.
const GAITS := {"walk_neutral_01": {"m": 1.01, "f": 1.21}, "walk_fast_01": {"m": 1.50, "f": 1.53}, "walk_stroll_01": {"m": .69, "f": .93},
	JOG: RUN_SPEED[JOG], RUN: RUN_SPEED[RUN]}
const WAITS := ["idle_neutral_01", "idle_waiting_01", "idle_waiting_02", "idle_look_around_01"]
const TEXTING := "cell_phone_textmessage"
const CALLING := "cell_phone_talk_01"
const TALKING := "gestic_talk_neutral_01"
const LISTENING := "gestic_listen_neutral_01"
const DUCK := {"m": [.9, 2.0], "f": [.35, 1.6]}      # accroupissement : s, instant où il commence dans l'animation ; accélération
const HIDING := "crouch_idle"
const FROZEN := .25                # s entre le sursaut et la suite

var acting := false                # il fait un geste de Personnage au lieu de vivre sa vie (voir Acteur)
var going := 0.0                   # m/s, droit devant lui
var fear_at := INF                 # premier sursaut (horloge du jeu)
var _route: Array[Vector3] = []    # points à rejoindre
var _then := ""                    # attitude à l'arrivée ; vide : il quitte la scène
var _escape: Array[Vector3] = []   # chemin de fuite ; vide : il s'accroupit
var _afraid := false
var _jump_at := INF                # dernier sursaut
var _clip := ""
var _own := 1.0                    # m/s de l'allure en cours, à sa taille
var _top := 0.0                    # m/s voulus
var _late := 0.0                   # s écoulées depuis la dernière pose

## size : taille par rapport au modèle ; more : animations de plus.
func prepare(id: String, size: float, more := []) -> void:
	setup(id, IDLES + ["idle_waiting_02", TEXTING, CALLING, TALKING, LISTENING, "crouch_in", "crouch_idle"] + GAITS.keys() + more)
	scale = Vector3.ONE * size
	anim.set_blend_time("crouch_in", "crouch_idle", .3)
	leave()

func leave() -> void:
	visible = false
	process_mode = PROCESS_MODE_DISABLED

func _appear(at: Vector3, heading: float, clip: String, rng: RandomNumberGenerator) -> void:
	begin("telephone" if clip in [TEXTING, CALLING] else "", false, rng)
	held.telephone.visible = item != ""
	held.telephone.get_child(1).visible = clip == TEXTING      # contre l'oreille, l'écran s'éteint
	position = at
	rotation.y = heading
	acting = false
	going = 0.0
	fear_at = INF
	_jump_at = INF
	_afraid = false
	_route.clear()
	_late = rng.randf() / 30.0         # les passants ne sont pas tous calculés à la même image
	# Le moteur ne recalcule plus la pose de lui-même : seulement à chaque anim.advance.
	anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	skel.set_process_internal(false)
	process_mode = PROCESS_MODE_INHERIT
	visible = true

## Déjà là, dans l'attitude donnée.
func stand(clip: String, at: Vector3, heading: float, rng: RandomNumberGenerator) -> void:
	_appear(at, heading, clip, rng)
	_play(clip, 0.0)
	anim.seek(rng.randf_range(.4, .9) * anim.current_animation_length, true)

## Marche d'un point à l'autre ; then : attitude une fois arrivé, vide s'il quitte la scène.
func walk(gait: String, path: Array[Vector3], then: String, rng: RandomNumberGenerator) -> void:
	_appear(path[0], atan2(path[1].x - path[0].x, path[1].z - path[0].z), then, rng)
	_route = path.slice(1)
	_then = then
	_pace(gait, rng.randf_range(.94, 1.06), 0.0)
	going = _top
	anim.seek(rng.randf() * anim.current_animation_length, true)

func _play(clip: String, blend: float) -> void:
	_clip = clip
	anim.speed_scale = 1.0
	anim.play(clip, blend)

func _pace(gait: String, factor: float, blend: float) -> void:
	_play(gait, blend)
	_own = GAITS[gait][_sex] * skel.motion_scale * scale.x
	_top = _own * factor

## Une détonation. Il sursaute à l'instant donné ; la première fois, il fuit ensuite par ce chemin, ou s'accroupit s'il est vide.
func scare(at: float, path: Array[Vector3]) -> void:
	if fear_at == INF:
		fear_at = at
		_escape = path
	startle(at)

## Un simple sursaut : un bruit fort, sans danger.
func startle(at: float) -> void:
	if _jump_at == INF or at > _jump_at + .5:
		_jump_at = at

func _process(delta: float) -> void:
	_late += delta
	if not (down() or acting) and _late < (1.0 / 70.0 if going > 0.0 or fear_at < INF else 1.0 / 32.0):
		return
	delta = minf(_late, .1)
	_late = 0.0
	if down() or acting:
		skel.set_process_internal(true)      # la pose est calculée même quand l'animation est figée
		going = move_toward(going, 0.0, 7.5 * delta)
		super(delta)
	else:
		_live(Tracker.now(), delta)
	position += Vector3(sin(rotation.y), 0, cos(rotation.y)) * going * delta
	anim.advance(delta)

func _live(now: float, delta: float) -> void:
	if now >= fear_at + FROZEN and not _afraid:
		_afraid = true
		_route = _escape
		_then = ""
		if _route.is_empty():
			_duck()
		else:
			_pace(JOG, 1.25 * speed, .25)
	_steer(delta, now >= fear_at)
	if _clip in GAITS:
		anim.speed_scale = maxf(going / _own, .3)
	elif _clip == "crouch_in":
		anim.speed_scale = DUCK[_sex][1] if anim.current_animation == "crouch_in" else 1.0
	_flinch(now)

func _duck() -> void:
	_play("crouch_in", .2)
	anim.seek(DUCK[_sex][0])
	anim.queue("crouch_idle")

## Avance vers le prochain point en tournant peu à peu ; ralentit tant qu'il lui tourne le dos.
func _steer(delta: float, scared: bool) -> void:
	var goal := 0.0
	if not _route.is_empty():
		var to := _route[0] - position
		var turn := angle_difference(rotation.y, atan2(to.x, to.z))
		var most := 5.0 if _afraid else 1.2
		rotation.y += clampf(turn * (8.0 if _afraid else 2.0), -most, most) * delta
		goal = _top * clampf(1.3 - absf(turn), .15, 1.0) * (.3 if scared and not _afraid else 1.0)
		if Vector2(to.x, to.z).length() < .5:
			_route.pop_front()
			if _route.is_empty() and _then == "":
				leave()
			elif _route.is_empty() and _then == HIDING:
				_duck()
			elif _route.is_empty():
				_play(_then, .5)
	going = move_toward(going, goal, (5.0 if scared else 2.0) * delta)

## Sursaut, puis dos rond en courant, ou mains sur la tête une fois accroupi.
func _flinch(now: float) -> void:
	var jump := _shock(now - _jump_at)
	var fear := smoothstep(FROZEN, FROZEN + .8, now - fear_at)
	gestes.bend = Vector3(.22 * jump + (.14 if _route else .30) * fear, 0, 0)
	gestes.nod = Vector3(.25 * jump + (.05 if _route else .35) * fear, 0, 0)
	gestes.drop = .07 * jump
	if fear > 0.0 and _route.is_empty() and gestes.at:
		var head: Transform3D = gestes.at.Head
		var turn := head.basis.orthonormalized() * _rest("Head").basis.orthonormalized().inverse()
		var base: Vector3 = head.origin - gestes.at.Spine2.origin + _rest("Spine2").origin      # les mains sont placées par rapport au buste
		for s in gestes.hands:
			var x := -1.0 if s == "R" else 1.0
			gestes.hands[s] = {"w": fear, "pos": base + turn * Vector3(.10 * x, .13, .01), "f": turn * Vector3(-.45 * x, .45, -.75).normalized(),
				"k": turn * Vector3(0, -.6, -.6).normalized(), "elbow": base + Vector3(.40 * x, -.05, .28), "curl": .35, "index": .3}

func _rest(bone: String) -> Transform3D:
	return skel.get_bone_global_rest(skel.find_bone("Bip01 " + bone))

## Vrai si un rayon passe assez près du corps pour que le calcul exact de l'impact vaille la peine.
func grazed(origin: Vector3, dir: Vector3) -> bool:
	var inv := skel.global_transform.affine_inverse()
	var o := inv * origin
	var d := (inv.basis * dir).normalized()
	return gestes.at.values().any(func(b): return (b.origin - o).cross(d).length() < .45)

func afraid() -> bool:
	return _afraid or super()
