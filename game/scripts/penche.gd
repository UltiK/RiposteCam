class_name Penche
extends RefCounted
## Place de la tête du tireur, de côté, en mètres : ce que la caméra voit, à défaut les flèches du clavier.
## Zéro est l'endroit où il se tient droit ; rest() le reprend.

const SHOULDERS := .38     # m entre les épaules d'un adulte : l'échelle de l'image, quelle que soit la distance
const MOST := .6           # m, au plus, de chaque côté
const AHEAD := .04         # s d'avance, pour l'affichage
const SMOOTH := .03        # s, fond les mesures de la caméra
const STILL := .7          # s sans bouger pour être au repos
const WITHIN := .04        # m, amplitude tolérée au repos
const NEAR := .22          # m : le nouveau repos se prend près de l'ancien
const PATIENCE := 5.0      # s, puis n'importe où : il a changé de place
const LOST := .6           # s sans voir la tête
const KEYS := .45          # m, au clavier

var x := 0.0               # m, vers la droite ; ce que montre l'image
var ready := false         # le repos est connu
var _zero := 0.0           # en largeurs d'image
var _width := 0.0          # largeur des épaules, au repos
var _raw: Array = []       # [instant, position, largeur], dernière seconde
var _speed := 0.0          # largeurs d'image par seconde
var _asked_at := 0.0
var _past: Array = []      # [instant, x] : où était l'image, pour les tirs connus en retard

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
	if _raw and t - _raw[-1][0] < .2:
		_speed = lerpf(_speed, (float(m.x) - _raw[-1][1]) / (t - _raw[-1][0]), .5)
	else:
		_speed = 0.0
	_raw.append([t, float(m.x), float(m.width)])
	while t - _raw[0][0] > 1.0:
		_raw.pop_front()

func step(delta: float) -> void:
	var t := Tracker.now()
	var to := 0.0
	if _raw and t - _raw[-1][0] < LOST * 3:      # perdue un instant, elle est restée là
		if not ready or _width == 0.0:      # vue après coup, alors qu'on jouait au clavier
			_settle(t)
		if _width > 0.0:
			var ahead := clampf(t - _raw[-1][0] + AHEAD, 0.0, .15) if seen() else 0.0
			to = (_raw[-1][1] + _speed * ahead - _zero) / _width * SHOULDERS
		x = lerpf(x, clampf(to, -MOST, MOST), 1.0 - exp(-delta / SMOOTH))
	else:
		ready = ready or t - _asked_at > (3.0 if Tracker.connected else 0.0)
		to = KEYS * (int(_held(KEY_RIGHT, KEY_D)) - int(_held(KEY_LEFT, KEY_A)))
		x = lerpf(x, to, 1.0 - exp(-delta / .09))
	_past.append([t, x])
	while t - _past[0][0] > 1.5:
		_past.pop_front()

static func _held(arrow: Key, letter: Key) -> bool:
	return Input.is_physical_key_pressed(arrow) or Input.is_physical_key_pressed(letter)

func _settle(t: float) -> void:
	var lately := _raw.filter(func(r): return t - r[0] < STILL + .1)
	if _raw[-1][0] - _raw[0][0] < STILL or lately.size() < 5:
		return
	var at := lately.map(func(r): return r[1])
	var wide := lately.map(func(r): return r[2])
	at.sort()
	wide.sort()
	var w: float = wide[wide.size() / 2]
	var mid: float = at[at.size() / 2]
	if w < .01 or (at[-1] - at[0]) / w * SHOULDERS > WITHIN:
		return
	if _width > 0.0 and absf(mid - _zero) / _width * SHOULDERS > NEAR and t - _asked_at < PATIENCE:
		return
	_zero = mid
	_width = w
	ready = true

## Où était l'image à cet instant.
func at(t: float) -> float:
	for i in range(_past.size() - 1, 0, -1):
		if _past[i - 1][0] <= t:
			return lerpf(_past[i - 1][1], _past[i][1], clampf((t - _past[i - 1][0]) / maxf(_past[i][0] - _past[i - 1][0], 1e-6), 0.0, 1.0))
	return x
