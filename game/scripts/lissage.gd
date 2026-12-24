class_name Lissage
extends RefCounted
## Position mesurée par la caméra, en mètres, sans son tremblement : très lissée quand elle ne bouge guère, presque pas quand elle bouge
## vite, pour ne pas prendre de retard (filtre « One Euro » de Casiez, Roussel et Vogel).

const CALM := .8           # Hz : au repos, plus bas lisse davantage
const FOLLOW := 9.0        # Hz de plus par m/s
const SPEED := 1.6         # Hz, lissage de la vitesse
const IDLE := .07          # m/s : en deçà, c'est du tremblement
const LOOSE := .006        # m : un écart plus petit ne se rattrape que lentement
const GAP := .2            # s sans mesure : on repart de la suivante
var at := Vector2.ZERO
var speed := Vector2.ZERO  # m/s ; nulle quand il ne fait que trembler
var _raw := Vector2.ZERO
var _rate := Vector2.ZERO
var _t := -INF

func add(p: Vector2, t: float) -> void:
	var dt := t - _t
	if dt <= 0.0:
		return
	if dt > GAP:
		at = p
		_rate = Vector2.ZERO
	else:
		_rate = _rate.lerp((p - _raw) / dt, _share(SPEED, dt))
	_raw = p
	_t = t
	var fast := maxf(_rate.length() - IDLE, 0.0)
	speed = _rate.normalized() * fast * smoothstep(0.0, .25, fast)
	if dt <= GAP:
		var off := p - at
		at += off * _share(CALM + FOLLOW * fast, dt) * smoothstep(-LOOSE, LOOSE, off.length())

static func _share(hz: float, dt: float) -> float:
	return 1.0 - exp(-TAU * hz * dt)
