class_name Passants
extends Node3D
## Les passants d'un lieu : une nouvelle scène à chaque manche, l'alarme aux détonations, les balles perdues.
## Réglages de chaque lieu : DecorPhoto.CROWDS.

const PEOPLE := ["male_adult_03", "male_adult_12", "male_business_02", "female_adult_09", "female_adult_14", "female_business_01"]
const APART := .9          # m, entre deux personnes ou leurs trajets
const BEHIND := 1.5        # m au moins derrière la personne à juger
const FLEE := .6           # part de ceux qui prendront la fuite ; les autres s'accroupiront
const MOODS := ["arrêté", "arrêté", "s'éloigne", "s'éloigne", "arrive"]
const WALKS := ["walk_neutral_01", "walk_neutral_01", "walk_fast_01", "walk_stroll_01"]

var _decor: Decor
var _half := .5            # demi-largeur du champ, en m par mètre de distance
var _rng := RandomNumberGenerator.new()
var _all: Array[Passant] = []
var _exits := {}           # passant -> [allée, côté] par où il fuirait
var _traces := {}          # passant -> endroits où il est ou passera
var _since := 0.0          # début de la scène
var _struck := 0           # passants touchés

func _init(decor: Decor, half: float, seed_: int) -> void:
	_decor = decor
	_half = half
	_rng.seed = seed_
	var names := PEOPLE.duplicate()
	for i in decor.crowd.cast:
		var p := Passant.new()
		add_child(p)
		p.prepare(_draw_from(names), _rng.randf_range(.94, 1.0))
		_all.append(p)

func _pick(list: Array):
	return list[_rng.randi() % list.size()]

func _draw_from(list: Array):
	return list.pop_at(_rng.randi() % list.size())

func present() -> Array:
	return _all.filter(func(p): return p.visible)

## Vide la scène, écran noir. Renvoie le nombre de passants touchés.
func clear() -> int:
	for p in _all:
		p.leave()
	_exits.clear()
	_traces.clear()
	var n := _struck
	_struck = 0
	return n

# --- mise en scène ----------------------------------------------------------------

## Nouvelle scène, écran noir, derrière une personne placée à « dist » mètres.
func stage(dist: float) -> void:
	_since = Tracker.now()
	var c := _decor.crowd
	var near := maxf(c.from, dist + BEHIND)
	var far := maxf(c.to, near + 6.0)
	var n := _rng.randi_range(c.count[0], c.count[1])
	var cast := _all.duplicate()
	if n > 2 and _rng.randf() < c.talk:
		_chat(_draw_from(cast), _draw_from(cast), near, far)
		n -= 2
	for i in n:
		_place(_draw_from(cast), near, far)

## Point d'une allée à « dist » mètres vers le fond ; side : de -1, bord gauche, à 1.
static func _on(way: Array, dist: float, side: float) -> Vector3:
	var i := 0
	while i < way.size() - 2 and -way[i + 1].z < dist:
		i += 1
	var p: Vector3 = way[i].lerp(way[i + 1], clampf(inverse_lerp(way[i].z, way[i + 1].z, -dist), 0.0, 1.0))
	return Vector3(p.x + p.y * side, 0, p.z)

## Trajet le long d'une allée, d'une distance à une autre.
static func _path(way: Array, a: float, b: float, side: float) -> Array[Vector3]:
	var r: Array[Vector3] = [_on(way, minf(a, b), side)]
	for q in way:
		if -q.z > minf(a, b) + .5 and -q.z < maxf(a, b) - .5:
			r.append(_on(way, -q.z, side))
	r.append(_on(way, maxf(a, b), side))
	if a > b:
		r.reverse()
	return r

## Réserve ce trajet à un passant si le sol y est libre et si personne d'autre n'y est ni n'y passera.
## Le dernier tronçon de l'allée, qui mène hors de vue, n'est pas contrôlé.
func _claim(p: Passant, path: Array[Vector3], way: Array) -> bool:
	var trace := PackedVector3Array()
	for i in path.size():
		var from := path[maxi(i - 1, 0)]
		var n := maxi(ceili(from.distance_to(path[i])), 1)
		for k in n:
			var q := from.lerp(path[i], (k + 1.0) / n)
			if q.z < way[-2].z:
				break
			if not _decor.is_free(q):
				return false
			for other in _traces.values():
				for o in other:
					if o.distance_squared_to(q) < APART * APART:
						return false
			trace.append(q)
	_traces[p] = trace
	return true

## Endroit où quelqu'un peut se tenir : dans le champ, avant le dernier tronçon de l'allée.
func _in_view(p: Vector3, way: Array) -> bool:
	return absf(p.x) < -p.z * _half * .95 and p.z > way[-2].z

func _place(p: Passant, near: float, far: float) -> void:
	for i in 14:
		var mood: String = _pick(MOODS)
		var flees := _rng.randf() < FLEE
		var way: Array = _pick(_decor.crowd.ways)
		var side := _rng.randf_range(-1.0, 1.0)
		var at := _rng.randf_range(near, far)
		var here := _on(way, at, side)
		var out := _path(way, at, -way[-1].z, side)
		var path: Array[Vector3] = [here]
		if mood == "s'éloigne":
			path = out
		elif mood == "arrive":      # et finit de côté : personne ne s'arrête face au tireur
			path = _path(way, at + 6.0, at, side)
			path.append(here + Vector3(_pick([-1.1, 1.1]), 0, -.2))
		var whole := path.duplicate()
		if flees and mood != "s'éloigne":
			whole.append_array(out)
		if not _in_view(here, way) or not _claim(p, whole, way):
			continue
		if flees:
			_exits[p] = [way, side]
		var clip: String = _pick(Passant.WAITS + [Passant.TEXTING, Passant.CALLING])
		if mood == "arrêté":
			p.stand(clip, here, atan2(-here.x, -here.z) + _rng.randf_range(.7, TAU - .7), _rng)
		else:
			p.walk(_pick(WALKS), path, clip if mood == "arrive" else "", _rng)
		return

## Deux personnes face à face : l'une parle, l'autre écoute.
func _chat(a: Passant, b: Passant, near: float, far: float) -> void:
	for i in 14:
		var way: Array = _pick(_decor.crowd.ways)
		var mid := _on(way, _rng.randf_range(near + .6, far), _rng.randf_range(-1.0, 1.0))
		var gap := Vector3(.55, 0, 0).rotated(Vector3.UP, _rng.randf() * TAU)
		if _in_view(mid, way) and _claim(a, [mid - gap], way):
			if _claim(b, [mid + gap], way):
				a.stand(Passant.TALKING, mid - gap, atan2(gap.x, gap.z), _rng)
				b.stand(Passant.LISTENING, mid + gap, atan2(-gap.x, -gap.z), _rng)
				_let_out(a, way)
				_let_out(b, way)
				return
			_traces.erase(a)

## Donne parfois une sortie à quelqu'un d'arrêté, du côté de l'allée où il se trouve, si elle est libre.
func _let_out(p: Passant, way: Array) -> void:
	var at := -p.position.z
	var x := _on(way, at, 0.0).x
	var side := clampf((p.position.x - x) / (_on(way, at, 1.0).x - x), -1.0, 1.0)
	if _rng.randf() < FLEE and _claim(p, _path(way, at, -way[-1].z, side), way):
		_exits[p] = [way, side]

# --- détonations et balles perdues --------------------------------------------------

func alarm() -> void:
	for p in present():
		var path: Array[Vector3] = []
		if p in _exits:
			var way: Array = _exits[p][0]
			var end: float = -way[-1].z
			path = _path(way, minf(-p.position.z + 1.5, end), end, _exits[p][1])
		p.scare(Tracker.now() + _rng.randf_range(.25, .9), path)

## Tir qui a manqué la personne à juger. Vrai s'il touche un passant, qui s'effondre.
func take(dir: Vector3, t: float) -> bool:
	if t < _since:
		return false
	var far := _decor.reach(dir) + .3
	var best := {}
	var who: Passant
	for p in present():
		if p.down() or not p.grazed(_decor.eye, dir):
			continue
		var h: Dictionary = p.hit(_decor.eye, dir, t)
		if h and _decor.eye.distance_to(h.world) < far:
			far = _decor.eye.distance_to(h.world)
			best = h
			who = p
	if who == null:
		return false
	who.mark(best)
	who.hurt(best, Tracker.now())
	who.fall(Tracker.now())
	_decor.puff(best.world, -dir, Color("8d8782"))
	_struck += 1
	return true
