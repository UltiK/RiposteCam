class_name Terrain
extends RefCounted
## Le sol d'un lieu : où l'on peut marcher, et par où entrer dans l'image ou en sortir sans apparaître ni disparaître à vue.

const CELL := .5           # m, maille du sol
const WIDE := 14           # m de part et d'autre du tireur
const DEEP := 36           # m devant lui
const ASIDE := .8          # m : au-delà du bord de l'image, une personne ne se voit plus

## Sorties : inside, dernier point à vue ; out, points jusqu'au point hors de vue ; side : -1 à gauche, 1 à droite, 0 au fond ;
## close : elle passe à côté du tireur.
var exits: Array[Dictionary] = []
## Abris : hide, derrière un obstacle qui cache tout le corps ; show, à un pas de là, à découvert.
var covers: Array[Dictionary] = []
var _decor: Decor
var _half := .5            # demi-largeur de l'image, en m par mètre de distance
var _grid := AStarGrid2D.new()

func _init(decor: Decor, half: float) -> void:
	_decor = decor
	_half = half
	_grid.region = Rect2i(-WIDE * 2, 0, WIDE * 4, DEEP * 2)
	_grid.cell_size = Vector2(CELL, CELL)
	_grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_grid.update()
	var solid := {}
	for x in range(-WIDE * 2, WIDE * 2):
		for d in DEEP * 2:
			var c := Vector2i(x, d)
			if not decor.is_free(_at(c)):
				solid[c] = true
				_grid.set_point_solid(c)
	for c in solid:      # on ne rase pas les murs
		for n in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			if _grid.is_in_boundsv(c + n) and not solid.has(c + n):
				_grid.set_point_weight_scale(c + n, 4.0)
	_find_exits()
	_find_covers()

static func _at(c: Vector2i) -> Vector3:
	return Vector3((c.x + .5) * CELL, 0, -(c.y + .5) * CELL)

static func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(-p.z / CELL))

## Demi-largeur de l'image à cette distance.
func edge(d: float) -> float:
	return _half * d

func _find_exits() -> void:
	for w in _decor.ways:
		var out: Array[Vector3] = [_floor(w[-1])]
		exits.append({"inside": _floor(w[-2]), "out": out, "side": 0, "close": false})
	for q in _decor.streets:
		var d := absf(q.z)
		var out: Array[Vector3] = [Vector3(signf(q.x) * maxf(edge(d) + ASIDE, absf(q.x) + 1.5), 0, q.z)]
		exits.append({"inside": _floor(q), "out": out, "side": int(signf(q.x)), "close": false})
	for s in [-1.0, 1.0]:
		for d in [2.4, 4.0, 5.5, 7.0, 9.0, 11.0, 13.0]:
			var out: Array[Vector3] = [Vector3(s * (edge(d) + ASIDE), 0, -d)]
			var inside := Vector3(s * maxf(edge(d) - .4, .3), 0, -d)
			if d < 3.0:
				inside = Vector3(s * .9, 0, -3.6)
			if clear(inside, out[0]):
				exits.append({"inside": inside, "out": out, "side": int(s), "close": d < 3.0})

## Un abri tous les mètres et demi au plus : le pas de côté le plus court, puis la place la plus dégagée.
func _find_covers() -> void:
	var found := []
	for x in range(-WIDE * 2, WIDE * 2):
		for d in range(7, 29):
			var show := _at(Vector2i(x, d))
			if _grid.is_point_solid(Vector2i(x, d)) or absf(show.x) > edge(-show.z) - .5:
				continue
			for side in [-1.0, 1.0]:
				for step in [.8, 1.0, 1.2, 1.4]:
					var hide := show + Vector3(side * step, 0, 0)
					if hidden(hide) and _has_edge(show, hide):
						found.append({"hide": hide, "show": show, "step": step})
						break
	found.sort_custom(func(a, b): return a.step < b.step)
	for c in found:
		if not covers.any(func(q): return q.hide.distance_to(c.hide) < 1.5):
			covers.append(c)

## Vrai si l'on passe d'un coup du fond à l'obstacle : on sort de derrière un pilier ou une voiture, pas à travers un mur.
func _has_edge(show: Vector3, hide: Vector3) -> bool:
	var last := INF
	for i in 41:
		var to := show.lerp(hide, i / 40.0) + Vector3(0, 1.1, 0) - _decor.eye
		var r := _decor.reach(to)
		if last < INF and last - r > 1.5 and r < to.length() - .3:
			return true
		last = r
	return false

## Vrai si le décor cache tout le corps de quelqu'un qui se tiendrait là, avec de la place entre l'obstacle et lui.
func hidden(p: Vector3) -> bool:
	for w in [-.3, 0.0, .3]:
		for h in [.15, .6, 1.1, 1.5, 1.85]:
			var to := p + Vector3(w, h, 0) - _decor.eye
			if _decor.reach(to) > to.length() - .9:
				return false
	return true

static func _floor(p: Vector3) -> Vector3:
	return Vector3(p.x, 0, p.z)

## Vrai si quelqu'un peut s'y tenir.
func open(p: Vector3) -> bool:
	return _decor.is_free(p)

## Vrai si l'on peut aller de a à b tout droit.
func clear(a: Vector3, b: Vector3) -> bool:
	var n := maxi(ceili(a.distance_to(b) / (CELL * .7)), 1)
	for i in n + 1:
		if not open(a.lerp(b, float(i) / n)):
			return false
	return true

## Vrai si rien ne gêne une course en ligne droite de p jusqu'au tireur.
func opens_on_you(p: Vector3) -> bool:
	return clear(p, p.normalized() * 2.5)

## Maille libre la plus proche ; le bord du sol pour qui se trouve plus loin.
func _nearest(p: Vector3) -> Vector2i:
	var c := _cell(p).clamp(_grid.region.position, _grid.region.end - Vector2i.ONE)
	for r in 6:
		for x in range(-r, r + 1):
			for y in range(-r, r + 1):
				var q := c + Vector2i(x, y)
				if maxi(absi(x), absi(y)) == r and _grid.is_in_boundsv(q) and not _grid.is_point_solid(q):
					return q
	return c

## Trajet de a à b en contournant les obstacles, sans le point de départ ; vide s'il n'y en a pas.
func route(a: Vector3, b: Vector3) -> Array[Vector3]:
	var r: Array[Vector3] = []
	if clear(a, b):
		r.append(b)
		return r
	var cells := _grid.get_id_path(_nearest(a), _nearest(b))
	if cells.is_empty():
		return r
	var here := a
	var i := 0
	while i < cells.size():      # on coupe au plus court tant que la voie est libre
		var k := i
		while k + 1 < cells.size() and clear(here, _at(cells[k + 1])):
			k += 1
		here = _at(cells[k])
		r.append(here)
		i = k + 1
	if r.size() > 1 and clear(r[-2], b):
		r.pop_back()
	r.append(b)
	return r

## De quelque part à une sortie, jusqu'au point hors de vue ; vide si elle est inaccessible.
func leave_by(from: Vector3, e: Dictionary) -> Array[Vector3]:
	var r := route(from, e.inside)
	if not r.is_empty():
		r.append_array(e.out)
	return r

## D'une sortie à un endroit, depuis le point hors de vue, qui vient en premier ; vide si l'endroit est inaccessible.
func come_by(e: Dictionary, to: Vector3) -> Array[Vector3]:
	var r := route(e.inside, to)
	if r.is_empty():
		return r
	r.push_front(e.inside)
	for p in e.out:
		r.push_front(p)
	return r

## Longueur d'un trajet.
static func length(from: Vector3, path: Array[Vector3]) -> float:
	var sum := 0.0
	for p in path:
		sum += from.distance_to(p)
		from = p
	return sum

## Endroit libre au hasard, à vue, entre deux distances ; margin : m au moins jusqu'au bord de l'image. INF s'il n'y en a pas.
func spot(rng: RandomNumberGenerator, near: float, far: float, margin := .5) -> Vector3:
	for i in 40:
		var d := rng.randf_range(near, far)
		var w := maxf(edge(d) - margin, 0.0)
		var p := Vector3(rng.randf_range(-w, w), 0, -d)
		if open(p):
			return p
	return Vector3.INF
