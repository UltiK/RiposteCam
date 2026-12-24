class_name Penche
extends RefCounted
## Place de la tête du tireur, de côté et en hauteur, en mètres : ce que la caméra voit, à défaut les flèches du clavier.
## Zéro est l'endroit où il se tient droit ; rest() le reprend.

const SHOULDERS := .38     # m entre les épaules d'un adulte : l'échelle de l'image, quelle que soit la distance
const MOST := .6           # m, au plus, de chaque côté
const AHEAD := .04         # s d'avance, pour l'affichage
const SMOOTH := .03        # s, fond les mesures de la caméra
const STILL := .7          # s sans bouger pour être au repos
const WITHIN := .04        # m, amplitude tolérée au repos
const NEAR := .22          # m : le nouveau repos se prend près de l'ancien
const PATIENCE := 1.5      # s immobile, puis n'importe où : il a changé de place
const BENT := .20          # m sous l'ancien repos : il n'est pas encore relevé, on l'attend
const AGES := 8.0          # s immobile, sauf si c'est la caméra qui a bougé
const MOVED := .18         # part de la largeur du visage : au-delà, il s'est approché ou éloigné
const ARRIVED := .4        # s immobile à sa nouvelle place
const GROWN := .10         # m au-dessus du repos : il n'était pas droit quand on l'a pris
const DRIFT := .05         # m : le repos ne se corrige pas pour moins
enum {NEVER, PLACE, ALWAYS}
const DEEP := 1.1          # m, au plus, vers le bas
const LOST := .6           # s sans voir la tête
const KEYS := .45          # m, au clavier
const PACE := .7           # m/s, au clavier en hauteur

var x := 0.0               # m, vers la droite ; ce que montre l'image
var drop := 0.0            # m, vers le bas ; de même
var stays := false         # au clavier, on reste où les flèches ont mené
var ready := false         # le repos est connu
var follows := NEVER       # une fois connu, le repos se corrige : jamais, s'il s'est approché, éloigné ou grandi, ou au moindre écart
var settled := false       # le repos est pris à sa place de tir : s'il s'approche de l'écran, on attend qu'il y revienne
var _zero := 0.0           # en largeurs d'image
var _high := 0.0           # hauteur au repos, de même
var _width := 0.0          # largeur des épaules, au repos
var _face := 0.0           # et du visage
var _raw: Array = []       # [instant, position, largeur, hauteur, visage], dernière seconde
var _calm := Lissage.new() # la même mesure, en mètres, sans son tremblement
var _asked_at := 0.0
var _held_since := 0.0     # depuis quand il est immobile là où on ne l'attend pas
var _looked_at := -INF     # dernière fois qu'on a cherché le repos
var _slip := Vector2.ZERO  # ce que le nouveau repos déplace, effacé en douceur
var _past: Array = []      # [instant, x, drop] : où était l'image, pour les tirs connus en retard

func _init() -> void:
	Tracker.message.connect(_hear)
	Tracker.send({"cmd": "lean", "on": true})
	_asked_at = Tracker.now()

func done() -> void:
	Tracker.send({"cmd": "lean", "on": false})

## Vrai si la caméra voit la tête.
func seen() -> bool:
	return not _raw.is_empty() and Tracker.now() - _raw[-1][0] < LOST

## Reprend l'endroit où il se tient droit, dès qu'il ne bouge plus.
func rest() -> void:
	ready = false
	_asked_at = Tracker.now()

func _hear(m: Dictionary) -> void:
	if m.get("type") != "head" or not m.seen:
		return
	var t: float = Tracker.now() - float(m.age)
	if _raw and t <= _raw[-1][0]:
		return
	_raw.append([t, float(m.x), float(m.width), float(m.get("y", 0.0)), float(m.get("face", m.width))])
	if _width > 0.0:
		_calm.add(_metres(_raw[-1][1], _raw[-1][3]), t)
	while t - _raw[0][0] > 1.0:
		_raw.pop_front()

## Vers la droite et vers le bas, à l'échelle des épaules.
func _metres(side: float, high: float) -> Vector2:
	return Vector2(side, -high) / _width * SHOULDERS

func step(delta: float) -> void:
	var t := Tracker.now()
	var to := Vector2.ZERO
	if _raw and t - _raw[-1][0] < LOST * 3:      # perdue un instant, elle est restée là
		if not ready or follows != NEVER or _width == 0.0:      # vue après coup, alors qu'on jouait au clavier
			_settle(t)
		if _width > 0.0:
			var ahead := clampf(t - _raw[-1][0] + AHEAD, 0.0, .15) if seen() else 0.0
			to = _calm.at + _calm.speed * ahead - _metres(_zero, _high) + _slip
			_slip *= exp(-delta / .25)
		x = lerpf(x, clampf(to.x, -MOST, MOST), 1.0 - exp(-delta / SMOOTH))
		drop = lerpf(drop, clampf(to.y, -.15, DEEP), 1.0 - exp(-delta / SMOOTH))
	else:
		if not ready and t - _asked_at > (3.0 if Tracker.connected else 0.0):
			ready = true
			if stays:
				x = 0.0
				drop = 0.0
		to = Vector2(int(_held(KEY_RIGHT, KEY_D)) - int(_held(KEY_LEFT, KEY_A)), int(_held(KEY_DOWN, KEY_S)) - int(_held(KEY_UP, KEY_W)))
		if stays:
			x = clampf(x + to.x * PACE * delta, -MOST, MOST)
			drop = clampf(drop + to.y * PACE * delta, 0.0, DEEP)
		else:
			x = lerpf(x, KEYS * to.x, 1.0 - exp(-delta / .09))
			drop = lerpf(drop, KEYS * maxf(to.y, 0.0), 1.0 - exp(-delta / .09))
	_past.append([t, x, drop])
	while t - _past[0][0] > 1.5:
		_past.pop_front()

static func _held(arrow: Key, letter: Key) -> bool:
	return Input.is_physical_key_pressed(arrow) or Input.is_physical_key_pressed(letter)

## Position, largeur des épaules, hauteur et largeur du visage s'il ne bouge plus depuis un instant ; vide sinon.
func _pose() -> Array:
	if not seen() or _raw[-1][0] - _raw[0][0] < STILL:
		return []
	var lately := _raw.filter(func(r): return _raw[-1][0] - r[0] < STILL)
	var mids := []
	var spread := 0.0
	for i in [1, 2, 3, 4]:
		var v := lately.map(func(r): return r[i])
		v.sort()
		mids.append(v[v.size() / 2])
		if i in [1, 3]:
			var odd := v.size() / 10      # mesures isolées
			spread = maxf(spread, v[-1 - odd] - v[odd])
	return mids if lately.size() >= 5 and minf(mids[1], mids[3]) > .01 and spread / mids[1] * SHOULDERS < WITHIN else []

## Il s'est approché ou éloigné : son visage n'a plus la même largeur.
func _elsewhere(pose: Array) -> bool:
	return absf(pose[3] / _face - 1.0) > MOVED

## De combien sa tête est plus basse qu'au repos, en m.
func _fallen(pose: Array) -> float:
	return (_high - pose[2]) / _width * SHOULDERS

func _settle(t: float) -> void:
	var pose := _pose()
	if pose.is_empty() or t - _looked_at > LOST:
		_held_since = t
	_looked_at = t
	if pose.is_empty():
		return
	if _width > 0.0:
		var off := (_metres(pose[0], pose[2]) - _metres(_zero, _high)).abs()
		var elsewhere := _elsewhere(pose)
		if ready and not elsewhere and (maxf(off.x, off.y) < DRIFT or (follows == PLACE and _fallen(pose) > -GROWN)):
			_held_since = t
			return
		var wait := ARRIVED if elsewhere else PATIENCE if off.x > NEAR else 0.0
		if near() or ((settled or not elsewhere) and _fallen(pose) > BENT):
			wait = AGES
		if t - _held_since < wait:
			return
	_zero = pose[0]
	_width = pose[1]
	_high = pose[2]
	_face = pose[3]
	_held_since = t
	_slip = Vector2(x, drop) if ready else Vector2.ZERO
	_calm = Lissage.new()      # l'échelle a pu changer
	_calm.add(_metres(_zero, _high), _raw[-1][0])
	ready = true

## Où était l'image à cet instant, de côté ; puis en hauteur.
func at(t: float) -> float:
	return _then(t, 1, x)

func low_at(t: float) -> float:
	return _then(t, 2, drop)

## Vrai s'il ne bouge plus depuis un instant, vu par la caméra.
func still() -> bool:
	return not _pose().is_empty()

## Vrai s'il est immobile, mais plus près ou plus loin qu'au repos.
func moved() -> bool:
	var pose := _pose()
	return pose and _width > 0.0 and _elsewhere(pose)

## Vrai s'il est plus près de l'écran qu'à sa place de tir. Une tête tournée paraît plus étroite, jamais plus large.
func near() -> bool:
	var pose := _pose()
	return settled and pose and _width > 0.0 and pose[3] > _face * (1.0 + MOVED)

## De combien il est accroupi, en m ; nul s'il bouge encore.
func crouched() -> float:
	var pose := _pose()
	return _fallen(pose) if pose and _width > 0.0 else 0.0

func _then(t: float, k: int, now: float) -> float:
	for i in range(_past.size() - 1, 0, -1):
		if _past[i - 1][0] <= t:
			return lerpf(_past[i - 1][k], _past[i][k], clampf((t - _past[i - 1][0]) / maxf(_past[i][0] - _past[i - 1][0], 1e-6), 0.0, 1.0))
	return now
