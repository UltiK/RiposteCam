class_name Passant
extends Personnage
## Un passant : il marche, attend, téléphone ou discute. Aux détonations, il sursaute, puis s'accroupit ou s'enfuit.
## Toujours loin du tireur, il n'est animé que 30 à 60 fois par seconde.

const GAITS := {"walk_neutral_01": {"m": 1.01, "f": 1.21}, "walk_fast_01": {"m": 1.50, "f": 1.53}, "walk_stroll_01": {"m": .69, "f": .93},
	JOG: {"m": 2.88, "f": 2.77}}      # m/s, vitesse d'origine : à cette allure, les pieds ne glissent pas
const WAITS := ["idle_neutral_01", "idle_waiting_01", "idle_waiting_02", "idle_look_around_01"]
const PHONES := ["cell_phone_textmessage", "cell_phone_talk_01"]
const TALK := "gestic_talk_neutral_01"
const LISTEN := "gestic_listen_neutral_01"
const DUCK := {"m": [.9, 2.0], "f": [.35, 1.6]}      # accroupissement : instant où il commence dans l'animation, accélération

var going := 0.0                   # m/s, droit devant lui
var fear_at := INF                 # début de la réaction (horloge du jeu)
var _way: Array[Vector3] = []      # points à rejoindre
var _then := ""                    # attitude à l'arrivée ; vide : il quitte la scène
var _escape: Array[Vector3] = []   # chemin de fuite ; vide : il s'accroupit
var _afraid := false
var _jump_at := INF                # dernier sursaut
var _clip := ""
var _own := 1.0                    # m/s de l'allure en cours, à sa taille
var _top := 0.0                    # m/s voulus
var _late := 0.0                   # s à rattraper depuis la dernière pose

## size : taille par rapport au modèle.
func prepare(id: String, size: float) -> void:
	setup(id, IDLES + ["idle_waiting_02", TALK, LISTEN, "crouch_in", "crouch_idle"] + PHONES + GAITS.keys())
	scale = Vector3.ONE * size
	if _sex == "f":
		skel.motion_scale = skel.get_bone_global_rest(skel.find_bone("Bip01")).origin.y / .92
	anim.set_blend_time("crouch_in", "crouch_idle", .3)
	# Les poses ne sont calculées qu'à la demande, par anim.advance.
	anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	leave()

func leave() -> void:
	visible = false
	process_mode = PROCESS_MODE_DISABLED

func _enter(at: Vector3, heading: float, phone: bool, rng: RandomNumberGenerator) -> void:
	begin("telephone" if phone else "", false, rng)
	held.telephone.visible = phone
	position = at
	rotation.y = heading
	going = 0.0
	fear_at = INF
	_jump_at = INF
	_afraid = false
	_way.clear()
	_late = 1.0
	skel.set_process_internal(false)
	process_mode = PROCESS_MODE_INHERIT
	visible = true

func stand(clip: String, at: Vector3, heading: float, rng: RandomNumberGenerator) -> void:
	_enter(at, heading, clip in PHONES, rng)
	_play(clip, 0.0)
	anim.seek(rng.randf_range(4.0, 9.0), true)

## Suit les points donnés, à partir du premier ; then : attitude une fois arrivé, vide s'il sort de la scène.
func walk(gait: String, path: Array[Vector3], then: String, rng: RandomNumberGenerator) -> void:
	_enter(path[0], atan2(path[1].x - path[0].x, path[1].z - path[0].z), then in PHONES, rng)
	_way = path.slice(1)
	_then = then
	_pace(gait, rng.randf_range(.94, 1.06), 0.0)
	going = _top
	anim.seek(rng.randf_range(0.0, 1.0), true)

func _play(clip: String, blend: float) -> void:
	_clip = clip
	anim.speed_scale = 1.0
	anim.play(clip, blend)

func _pace(gait: String, factor: float, blend: float) -> void:
	_play(gait, blend)
	_own = GAITS[gait][_sex] * skel.motion_scale * scale.x
	_top = _own * factor

## Une détonation : il réagit à l'instant donné et fuit par ce chemin, ou s'accroupit s'il n'y en a pas. Ensuite, il sursaute encore.
func scare(at: float, path: Array[Vector3]) -> void:
	if fear_at == INF:
		fear_at = at
		_escape = path
	if _jump_at == INF or at > _jump_at + .5:
		_jump_at = at

func _process(delta: float) -> void:
	_late += delta
	if _late < (1.0 / 60.0 if going > 0.0 or fear_at < INF else 1.0 / 30.0) and not down():
		return
	delta = minf(_late, .25)
	_late = 0.0
	if down():
		skel.set_process_internal(true)
		going = move_toward(going, 0.0, 7.5 * delta)
		super(delta)
	else:
		_live(Tracker.now(), delta)
	position += Vector3(sin(rotation.y), 0, cos(rotation.y)) * going * delta
	anim.advance(delta)

func _live(now: float, delta: float) -> void:
	if now >= fear_at and not _afraid:
		_afraid = true
		_way = _escape
		_then = ""
		if _way.is_empty():
			_play("crouch_in", .2)
			anim.seek(DUCK[_sex][0])
			anim.queue("crouch_idle")
		else:
			_pace(JOG, 1.3, .25)
	_steer(delta)
	if _clip in GAITS:
		anim.speed_scale = maxf(going / _own, .3)
	elif _clip == "crouch_in":
		anim.speed_scale = DUCK[_sex][1] if anim.current_animation == "crouch_in" else 1.0
	_flinch(now)

## Avance vers le prochain point en tournant peu à peu ; ralentit tant qu'il lui tourne le dos.
func _steer(delta: float) -> void:
	var goal := 0.0
	if not _way.is_empty():
		var to := _way[0] - position
		var turn := angle_difference(rotation.y, atan2(to.x, to.z))
		var most := 5.0 if _afraid else 1.2
		rotation.y += clampf(turn * (8.0 if _afraid else 2.0), -most, most) * delta
		goal = _top * clampf(1.3 - absf(turn), .15, 1.0)
		if Vector2(to.x, to.z).length() < .5:
			_way.pop_front()
			if _way.is_empty() and _then == "":
				leave()
			elif _way.is_empty():
				_play(_then, .5)
	going = move_toward(going, goal, (5.0 if _afraid else 2.0) * delta)

## Sursaut, puis dos rond en courant, ou mains sur la tête une fois accroupi.
func _flinch(now: float) -> void:
	var jump := _shock(now - _jump_at)
	var fear := smoothstep(.1, .9, now - fear_at)
	gestes.bend = Vector3(.22 * jump + (.14 if _way else .30) * fear, 0, 0)
	gestes.nod = Vector3(.25 * jump + (.05 if _way else .35) * fear, 0, 0)
	gestes.drop = .07 * jump
	gestes.planted = going < .1
	if fear > 0.0 and _way.is_empty():
		var head: Vector3 = gestes.at.Head.origin - gestes.at.Spine2.origin + skel.get_bone_global_rest(skel.find_bone("Bip01 Spine2")).origin
		for s in ["R", "L"]:
			var x := -1.0 if s == "R" else 1.0
			gestes.hands[s] = {"w": fear, "pos": head + Vector3(.09 * x, .15, .02), "f": Vector3(-.5 * x, .5, -.6).normalized(),
				"k": Vector3(0, -.4, -1).normalized(), "elbow": head + Vector3(.40 * x, -.05, .28), "curl": .35, "index": .3}

## Vrai si un rayon passe assez près du corps pour que le calcul exact de l'impact vaille la peine.
func grazed(origin: Vector3, dir: Vector3) -> bool:
	var inv := skel.global_transform.affine_inverse()
	var o := inv * origin
	var d := (inv.basis * dir).normalized()
	for b in gestes.at.values():
		if (b.origin - o).cross(d).length() < .45:
			return true
	return false
