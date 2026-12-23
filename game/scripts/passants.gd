class_name Passants
extends Node3D
## Les passants d'un lieu : qui est là, où et ce qu'il fait, à chaque manche ; alarme aux détonations ; balles perdues.
## Les réglages de chaque lieu sont dans DecorPhoto.CROWDS.

const PEOPLE := ["male_adult_03", "male_adult_12", "male_business_02", "female_adult_09", "female_adult_14", "female_business_01"]
const APART := .9          # m, entre deux personnes ou leurs trajets
const BEHIND := 1.5        # m, derrière la personne à juger
const FLEE := .6           # part de ceux qui s'enfuient, s'ils ont le champ libre ; les autres s'accroupissent

var struck := 0            # passants touchés depuis la dernière scène
var _decor: Decor
var _half := .5            # demi-largeur du champ, en m par mètre de distance
var _rng := RandomNumberGenerator.new()
var _all: Array[Passant] = []
var _ways := {}            # passant -> son allée
var _traces := {}          # passant -> endroits où il est ou passera

func _init(decor: Decor, half: float, seed_: int) -> void:
	_decor = decor
	_half = half
	_rng.seed = seed_
	for id in _shuffled(PEOPLE).slice(0, decor.crowd.cast):
		var p := Passant.new()
		add_child(p)
		p.prepare(id, _rng.randf_range(.94, 1.0))
		_all.append(p)

func _shuffled(a: Array) -> Array:
	var r := a.duplicate()
	for i in range(r.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var x = r[i]
		r[i] = r[j]
		r[j] = x
	return r

func present() -> Array:
	return _all.filter(func(p): return p.visible)

## Vide la scène, écran noir. Renvoie le nombre de passants touchés.
func clear() -> int:
	for p in _all:
		p.leave()
	_ways.clear()
	_traces.clear()
	var n := struck
	struck = 0
	return n

# --- mise en scène ----------------------------------------------------------------

## Nouvelle scène, écran noir, derrière une personne placée à « dist » mètres.
func stage(dist: float) -> void:
	var c := _decor.crowd
	var near := maxf(c.from, dist + BEHIND)
	var far := maxf(c.to, near + 6.0)
	var n := _rng.randi_range(c.count[0], c.count[1])
	var cast := _shuffled(_all)
	if n > 2 and _rng.randf() < c.talk:
		_chat(cast.pop_back(), cast.pop_back(), near, far)
		n -= 2
	for i in n:
		_place(cast.pop_back(), near, far)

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

## Vrai si ce trajet est dégagé : sol libre dans le décor, et personne d'autre dessus. L'allée finit cachée : rien à y vérifier.
func _fits(path: Array[Vector3], way: Array, who: Passant) -> bool:
	for q in _trace(path):
		if q.z > way[-2].z and not _decor.is_free(q):
			return false
		for p in _traces:
			if p != who:
				for o in _traces[p]:
					if o.distance_squared_to(q) < APART * APART:
						return false
	return true

## Un point tous les mètres environ.
static func _trace(path: Array[Vector3]) -> PackedVector3Array:
	var r := PackedVector3Array([path[0]])
	for i in path.size() - 1:
		var n := ceili(path[i].distance_to(path[i + 1]))
		for k in n:
			r.append(path[i].lerp(path[i + 1], (k + 1.0) / n))
	return r

func _pick(list: Array):
	return list[_rng.randi() % list.size()]

func _seen(p: Vector3) -> bool:
	return absf(p.x) < -p.z * _half * .95

func _settle(p: Passant, way: Array, path: Array[Vector3]) -> void:
	_ways[p] = way
	_traces[p] = _trace(path)

## Une personne seule : arrêtée, qui s'éloigne, ou qui approche puis s'arrête.
func _place(p: Passant, near: float, far: float) -> void:
	for i in 14:
		var way: Array = _pick(_decor.crowd.ways)
		var side := _rng.randf_range(-1.0, 1.0)
		var at := _rng.randf_range(near, far)
		var mood := _rng.randf()
		var path: Array[Vector3] = [_on(way, at, side)]
		if mood > .7:
			path = _path(way, at + 5.0, near + _rng.randf_range(0.0, 2.0), side)
		elif mood > .35:
			path = _path(way, at, -way[-1].z, side)
		if not _seen(path[0]) or not _fits(path, way, p):
			continue
		_settle(p, way, path)
		if path.size() == 1:
			p.stand(_pick(Passant.WAITS + Passant.PHONES), path[0], atan2(-path[0].x, -path[0].z) + _rng.randf_range(.7, TAU - .7), _rng)
		else:
			p.walk(["walk_neutral_01", "walk_neutral_01", "walk_fast_01", "walk_stroll_01"][_rng.randi() % 4], path,
				_pick(Passant.WAITS + Passant.PHONES) if mood > .7 else "", _rng)
		return

func _chat(a: Passant, b: Passant, near: float, far: float) -> void:
	for i in 14:
		var way: Array = _pick(_decor.crowd.ways)
		var mid := _on(way, _rng.randf_range(near + .6, far), _rng.randf_range(-1.0, 1.0))
		var gap := Vector3(.55, 0, 0).rotated(Vector3.UP, _rng.randf() * TAU)
		if _seen(mid) and _fits([mid - gap], way, a) and _fits([mid + gap], way, b):
			_settle(a, way, [mid - gap])
			_settle(b, way, [mid + gap])
			a.stand(Passant.TALK, mid - gap, atan2(gap.x, gap.z), _rng)
			b.stand(Passant.LISTEN, mid + gap, atan2(-gap.x, -gap.z), _rng)
			return

# --- détonations et balles perdues --------------------------------------------------

func alarm() -> void:
	var now := Tracker.now()
	var calm := present().filter(func(p): return p.fear_at == INF)
	for p in calm:
		_traces[p] = PackedVector3Array([p.position])
	for p in present():
		var path: Array[Vector3] = []
		if p in calm and _rng.randf() < FLEE:
			path = _escape(p)
			if path:
				_traces[p] = _trace(path)
		p.scare(now + _rng.randf_range(.25, .9), path.slice(1))

## Chemin dégagé jusqu'au bout de l'allée, hors de vue ; vide s'il n'y en a pas.
func _escape(p: Passant) -> Array[Vector3]:
	var way: Array = _ways[p]
	var end: float = -way[-1].z
	for i in 6:
		var from := minf(-p.position.z + 2.0, end)
		var path: Array[Vector3] = [p.position]
		var mid := _on(way, from, 0.0)
		var wide := maxf(_on(way, from, 1.0).x - mid.x, .1)
		path.append_array(_path(way, from, end, clampf((p.position.x - mid.x) / wide + _rng.randf_range(-.4, .4) * i, -1.0, 1.0)))
		if _fits(path, way, p):
			return path
	return []

## Tir qui a manqué la personne à juger. Vrai s'il touche un passant, qui s'effondre.
func take(dir: Vector3, t: float) -> bool:
	var best := {}
	var who: Passant
	for p in present():
		if p.down() or not p.grazed(_decor.eye, dir):
			continue
		var h: Dictionary = p.hit(_decor.eye, dir, t)
		if h and (best.is_empty() or _decor.eye.distance_to(h.world) < _decor.eye.distance_to(best.world)):
			best = h
			who = p
	if best.is_empty() or _decor.eye.distance_to(best.world) > _decor.reach(dir) + .3:
		return false
	who.mark(best)
	who.resist = 1
	who.hurt(best, Tracker.now())
	who.fall(Tracker.now())
	_decor.puff(best.world, -dir, Color("8d8782"))
	struck += 1
	return true
