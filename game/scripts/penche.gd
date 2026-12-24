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
const PATIENCE := 5.0      # s, puis n'importe où : il a changé de place
const BENT := .10          # m sous l'ancien repos : il n'est pas encore relevé, on l'attend
const AGES := 15.0         # s, sauf si c'est la caméra qui a bougé
const DEEP := 1.1          # m, au plus, vers le bas
const LOST := .6           # s sans voir la tête
const KEYS := .45          # m, au clavier
const PACE := .7           # m/s, au clavier en hauteur

var x := 0.0               # m, vers la droite ; ce que montre l'image
var drop := 0.0            # m, vers le bas ; de même
var stays := false         # au clavier, on reste où les flèches ont mené
var ready := false         # le repos est connu
var _zero := 0.0           # en largeurs d'image
var _high := 0.0           # hauteur au repos, de même
var _width := 0.0          # largeur des épaules, au repos
var _raw: Array = []       # [instant, position, largeur, hauteur], dernière seconde
var _calm := Lissage.new() # la même mesure, en mètres, sans son tremblement
var _asked_at := 0.0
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
	_raw.append([t, float(m.x), float(m.width), float(m.get("y", 0.0))])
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
		if not ready or _width == 0.0:      # vue après coup, alors qu'on jouait au clavier
			_settle(t)
		if _width > 0.0:
			var ahead := clampf(t - _raw[-1][0] + AHEAD, 0.0, .15) if seen() else 0.0
			to = _calm.at + _calm.speed * ahead - _metres(_zero, _high)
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

func _settle(t: float) -> void:
	var lately := _raw.filter(func(r): return t - r[0] < STILL + .1)
	if _raw[-1][0] - _raw[0][0] < STILL or lately.size() < 5:
		return
	var sorted := range(1, 4).map(func(i):
		var v := lately.map(func(r): return r[i])
		v.sort()
		return v)
	var mids := sorted.map(func(v): return v[v.size() / 2])
	var mid: float = mids[0]
	var w: float = mids[1]
	if w < .01 or maxf(sorted[0][-1] - sorted[0][0], sorted[2][-1] - sorted[2][0]) / w * SHOULDERS > WITHIN:
		return
	if _width > 0.0 and (_high - mids[2]) / _width * SHOULDERS > BENT and t - _asked_at < AGES:
		return
	if _width > 0.0 and absf(mid - _zero) / _width * SHOULDERS > NEAR and t - _asked_at < PATIENCE:
		return
	_zero = mid
	_high = mids[2]
	_width = w
	_calm = Lissage.new()      # l'échelle a pu changer
	_calm.add(_metres(mid, _high), _raw[-1][0])
	ready = true

## Où était l'image à cet instant, de côté ; puis en hauteur.
func at(t: float) -> float:
	return _then(t, 1, x)

func low_at(t: float) -> float:
	return _then(t, 2, drop)

## Vrai s'il ne bouge plus depuis un instant, vu par la caméra.
func still() -> bool:
	if not seen() or _width == 0.0 or _raw[-1][0] - _raw[0][0] < STILL:
		return false
	var ys := _raw.filter(func(r): return _raw[-1][0] - r[0] < STILL).map(func(r): return r[3])
	return (ys.max() - ys.min()) / _width * SHOULDERS < WITHIN

func _then(t: float, k: int, now: float) -> float:
	for i in range(_past.size() - 1, 0, -1):
		if _past[i - 1][0] <= t:
			return lerpf(_past[i - 1][k], _past[i][k], clampf((t - _past[i - 1][0]) / maxf(_past[i][0] - _past[i - 1][0], 1e-6), 0.0, 1.0))
	return now
