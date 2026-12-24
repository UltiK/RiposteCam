class_name Immersion
extends SceneVivante
## Ronde : la vie du lieu suit son cours et des événements surviennent sans prévenir, dangereux ou non. Rien ne s'affiche pendant la
## scène, le bilan raconte tout. Après des coups de feu, un noir et l'heure qui avance ramènent le calme.

## events : nombre d'événements ; rest : s de calme entre deux ; fires : s entre l'arme visible et le tir ; hits : impacts au thorax
## nécessaires, au plus ; pace, hold : course au couteau, voir Assaut ; doubt : part de gestes hésitants.
const LEVELS := {
	"decouverte": {"name": "Découverte", "events": 8, "rest": [4.0, 8.0], "fires": [2.6, 3.4], "hits": 1, "pace": .6, "hold": .8, "doubt": .2,
		"about": "Les agresseurs prennent leur temps.\nUn impact au thorax suffit."},
	"entrainement": {"name": "Entraînement", "events": 10, "rest": [3.0, 8.0], "fires": [1.9, 2.7], "hits": 2, "pace": .85, "hold": .3, "doubt": .35,
		"about": "Ils vont plus vite.\nUn ou deux impacts au thorax."},
	"reel": {"name": "Réel", "events": 12, "rest": [2.0, 8.0], "fires": [1.4, 2.1], "hits": 3, "pace": 1.0, "hold": 0.0, "doubt": .35,
		"about": "Vitesse réelle, parfois deux à la fois.\nUn à trois impacts au thorax."},
}
## Libellé du bilan, quand l'événement est dangereux puis quand il ne l'est pas ; vide s'il n'existe pas ainsi.
const EVENTS := {
	"arme": ["Quelqu'un sort une arme", ""],
	"couteau": ["Attaque au couteau", ""],
	"telephone": ["", "Quelqu'un sort un téléphone"],
	"mains": ["", "Quelqu'un lève les mains"],
	"coureur": ["", "Quelqu'un court vers vous"],
	"dispute": ["Dispute : l'un s'arme", "Dispute sans suite"],
	"petard": ["", "Pétard"],
	"panne": ["Panne de lumière : une menace", "Panne de lumière sans danger"],
	"fusillade": ["Fusillade", ""],
	"poursuite": ["Poursuite au couteau", ""],
	"duo": ["Deux personnes, une arme", "Deux personnes sans arme"],
	"malaise": ["", "Malaise"],
}
## Ce qui peut arriver dans chaque lieu : événements dangereux, puis inoffensifs.
const HERE := {
	"sous_sol": [["arme", "panne", "couteau", "duo", "dispute"], ["telephone", "panne", "mains", "duo", "malaise", "dispute"]],
	"parking": [["arme", "panne", "couteau", "duo", "dispute", "poursuite"], ["telephone", "panne", "mains", "coureur", "duo", "dispute"]],
	"ruelle": [["arme", "couteau", "dispute", "poursuite", "duo", "fusillade"], ["telephone", "petard", "mains", "coureur", "dispute", "malaise", "duo"]],
	"gare": [["fusillade", "arme", "couteau", "dispute", "poursuite", "duo"], ["coureur", "telephone", "petard", "malaise", "dispute", "mains", "duo"]],
	"boite": [["fusillade", "dispute", "arme", "couteau", "poursuite", "duo"], ["dispute", "petard", "telephone", "malaise", "coureur", "mains", "duo"]],
}
const STARTS := {"sous_sol": 1270, "parking": 1360, "ruelle": 1395, "gare": 485, "boite": 150}      # heure de départ, en minutes
const RANK := ["touchée", "anticipé", "tardive", "échappée"]      # de la meilleure issue à la pire
const STUCK := 45.0        # s, un événement ne dure jamais plus
const PLACED := 8.0        # s pour trouver où le faire ; ensuite, un autre le remplace

var level: Dictionary = LEVELS[Session.level]
var event := {}            # en cours : {name, hostile, t, end, hurt, stray, clock}
var _deck: Array = []
var _next_at := 0.0
var _clock := 0.0          # minutes, heure de la scène
var _started := Tracker.now()
var _dark_from := INF      # panne : début
var _dark_to := INF        # et fin

func _ready() -> void:
	intro = "Observez. Tirez seulement pour arrêter une personne armée"
	count = level.events
	fires = level.fires
	hits = level.hits
	_clock = STARTS[place]
	_open(_fit(clampf(real_fov(), FOV, 60.0)), DEPTH, Vector2(1.05, 6.0))
	_deck = _draw_events()
	_stage()
	_next_at = Tracker.now() + 6.0

## Moitié d'événements dangereux, dans un ordre imprévisible, sans deux fois de suite le même ; le premier ne l'est jamais.
func _draw_events() -> Array:
	var kinds := []
	for h in 2:
		var pile := []
		while pile.size() < count:
			pile.append_array(shuffled(HERE[place][h]))
		kinds.append(pile)
	var order := shuffled(range(1, count).map(func(i): return i <= ceili(count / 2.0)))
	order.push_front(false)
	var r := []
	for hostile in order:
		var pile: Array = kinds[int(not hostile)]
		var i := 0
		if r and pile[0] == r[-1][0]:
			i = 1
		r.append([pile.pop_at(i), hostile])
	return r

func clock() -> String:
	var m := int(_clock + (Tracker.now() - _started) / 60.0) % 1440
	return "%d h %02d" % [m / 60, m % 60]

# --- déroulement --------------------------------------------------------------------

func _direct(t: float) -> void:
	_flicker(t)
	if event.is_empty():
		if t >= _next_at and _veil_to == 0.0 and rounds.size() < count:
			_begin(t)
		return
	var mine: Array = threats.filter(func(m): return m.event == event.t)
	if mine and mine.all(func(m): return m.outcome != ""):
		event.end = minf(event.end, mine.map(func(m): return m.end).max() + FALL_TIME)
	if event.dist == 0.0 and event.end == INF and t > event.t + PLACED and threats.all(func(m): return m.outcome != ""):
		event = event.duplicate()      # les essais de l'événement remplacé s'arrêtent d'eux-mêmes
		event.t = t
		event.name = "arme" if event.hostile else "telephone"
		call("_" + event.name, event.hostile)
	if t > event.t + STUCK:
		event.end = t
	if t >= event.end:
		_finish(mine)

func _begin(t: float) -> void:
	var e: Array = _deck[rounds.size()]
	event = {"name": e[0], "hostile": e[1], "t": t, "end": INF, "hurt": 0, "stray": 0, "clock": clock(), "taken": taken, "victims": victims, "dist": 0.0}
	call("_" + e[0], e[1])

## Rien de dangereux ne viendra plus : l'événement se termine dans quelques secondes.
func _done(delay: float) -> void:
	if event:
		event.end = minf(event.end, Tracker.now() + delay)

func _finish(mine: Array) -> void:
	var worst := {}
	for m in mine:
		if m.outcome == "":
			m.outcome = "échappée"
		if worst.is_empty() or RANK.find(m.outcome) > RANK.find(worst.outcome):
			worst = m
	var r: Dictionary
	if worst:
		r = _record(worst, worst.who)
		r.shots = 0
		r.shot_list = []
		for m in mine:
			r.shot_list.append_array(m.shots)
		r.shots = r.shot_list.size()
	else:
		r = {"threat": false, "item": event.name, "hesitation": false, "outcome": "correct", "zone": null, "how": "", "reaction_s": null, "stop_s": null,
			"needed": null, "shots": 0, "shot_list": [], "distance_m": snappedf(event.dist, .1)}
		if event.hurt > 0:
			r.outcome = "erreur"
		elif event.stray > 0:
			r.outcome = "pour rien"
	r.shots += event.hurt + event.stray
	r.merge({"event": EVENTS[event.name][int(not event.hostile)], "clock": event.clock, "bystanders": event.hurt, "stray": event.stray,
		"taken": taken - event.taken, "victims": victims - event.victims, "foes": mine.size(), "hostile": event.hostile, "lasts": Tracker.now() - event.t})
	rounds.append(r)
	event = {}
	var t := Tracker.now()
	_next_at = t + rng.randf_range(level.rest[0], level.rest[1])
	if rounds.size() == count:
		Session.store(_result())
		_veil_to = 1.0
		_veil_text = ""
		after(1.6, func(): goto.emit("debrief", {}))
	elif not calm or people.any(func(p): return p.visible and p.down()):
		_clock += rng.randi_range(9, 24)
		_next_at += 2.8
		cut(clock(), _stage)

func _threaten(p: Acteur, item: String, burst := 4) -> Dictionary:
	var m := super(p, item, burst)
	m.event = event.t
	p.pace = level.pace
	p.hold = level.hold
	return m

func _mistake(_who: Acteur) -> void:
	if event:
		event.hurt += 1
		if not event.hostile:
			_done(FALL_TIME)

func _stray() -> void:
	if event:
		event.stray += 1
		if not event.hostile:
			_done(FALL_TIME)

func _struck() -> void:
	Ambiance.play("touche")

func _result() -> Dictionary:
	return {"mode": "immersion", "version": 1, "level": Session.level, "place": place, "rounds": rounds, "duration_s": roundi(Tracker.now() - _started)}

func _hud() -> void:
	if rounds.is_empty() and event.is_empty() and Tracker.now() - _started < 6.0:
		_brief()

# --- acteurs ------------------------------------------------------------------------

func _doubts() -> bool:
	return rng.randf() < level.doubt

## Vrai s'il est bien à vue, seul devant le tireur et les mains libres.
func _ready_to_act(p: Acteur, near: float, far: float, lane: bool) -> bool:
	var d := _flat(p.position)
	if d < near or d > far or absf(p.position.x) > ground.edge(d) - .5 or not ground.open(p.position):
		return false
	if p.held.telephone.visible or (lane and not ground.opens_on_you(p.position)):
		return false
	return not people.any(func(q): return q != p and q.visible and _flat(q.position) < d and absf(q.position.x * d / _flat(q.position) - p.position.x) < .7)

## Trouve quelqu'un à cette distance parmi les passants, ou fait venir quelqu'un, puis appelle do(personne).
func _someone(near: float, far: float, do: Callable, lane := false) -> void:
	for p in shuffled(people):
		if p.visible and not p.busy and not p.down() and _ready_to_act(p, near, far, lane):
			p.busy = true
			event.dist = _flat(p.position)
			do.call(p)
			return
	var p := _spare()
	for i in 30 if p else 0:
		var s := ground.spot(rng, near, far, .8)
		if s != Vector3.INF and not _crowded(s) and (not lane or ground.opens_on_you(s)):
			var by := ground.exits.filter(func(e): return not e.close)
			by.sort_custom(func(a, b): return a.inside.distance_squared_to(s) < b.inside.distance_squared_to(s))
			if _come(p, by[rng.randi() % mini(2, by.size())], s, Passant.WAITS[rng.randi() % Passant.WAITS.size()], "walk_neutral_01" if rng.randf() < .6 else "walk_fast_01"):
				p.busy = true
				event.dist = _flat(s)
				when(func(): return p.settled() or not p.visible, func(): if _still(p): do.call(p))
				return
	_retry(func(): _someone(near, far, do, lane))

## Rien ne convenait : nouvel essai dans une demi-seconde, si c'est encore le même événement.
func _retry(do: Callable) -> void:
	var e := event
	after(.5, func():
		if is_same(event, e):
			do.call())

## Il est toujours là, et rien ne l'a effrayé ni touché entre-temps ; sinon l'événement tourne court.
func _still(p: Acteur) -> bool:
	if p.visible and not p.down() and p.fear_at == INF:
		return true
	_done(1.0)
	return false

## Reprend sa route après un geste sans danger, et l'événement se termine.
func _resume(p: Acteur, delay: float) -> void:
	after(delay, func():
		if _still(p):
			p.busy = false
			_send_off(p)
			_done(1.5))

# --- événements ---------------------------------------------------------------------

func _arme(_hostile: bool) -> void:
	_someone(4.2, 8.5, func(p):
		p.act("arme", _doubts())
		_threaten(p, "arme"))

func _couteau(_hostile: bool) -> void:
	_someone(7.0, 12.5, func(p):
		p.act("couteau", _doubts())
		_threaten(p, "couteau"), true)

func _telephone(_hostile: bool) -> void:
	_someone(3.8, 8.0, func(p):
		p.act("telephone", rng.randf() < .6)
		_resume(p, rng.randf_range(4.0, 6.0)))

func _mains(_hostile: bool) -> void:
	_someone(3.8, 9.0, func(p):
		p.act("mains", rng.randf() < .4)
		_resume(p, rng.randf_range(3.5, 5.5)))

## Sorties d'où l'on accourt vers le tireur, au hasard ; les plus lointaines en dernier recours.
func _afar() -> Array:
	var r := shuffled(ground.exits.filter(func(e): return not e.close and _flat(e.inside) > 7.0))
	return r.filter(func(e): return _flat(e.inside) < 23.0) + r.filter(func(e): return _flat(e.inside) >= 23.0)

## Quelqu'un accourt, mains vides, et passe à côté du tireur.
func _coureur(_hostile: bool) -> void:
	var p := _spare()
	var near := ground.exits.filter(func(e): return e.close)
	for e in _afar():
		for out in shuffled(near):
			var path := ground.leave_by(e.inside, out)
			if p and not path.is_empty():
				path.push_front(e.inside)
				for q in e.out:
					path.push_front(q)
				p.busy = true
				p.walk(Personnage.JOG, path, "", rng)
				p.hurry(1.35)
				event.dist = _flat(e.inside)
				Ambiance.play("course", p.position)
				when(func(): return not p.visible or p.down(), func(): _done(1.5))
				return
	_telephone(false)

## Deux personnes haussent le ton. Sans suite, l'une s'en va ; sinon elle s'arme contre l'autre.
func _dispute(hostile: bool) -> void:
	_together(5.0, 8.5, 1.1, func(a, b):
		var mid: Vector3 = (a.position + b.position) / 2
		a.facing = b.position
		b.facing = a.position
		a.argue()
		b.argue()
		Ambiance.play("dispute", mid + Vector3(0, 1.5, 0))
		after(rng.randf_range(3.5, 6.5), func():
			if not (_still(a) and _still(b)):
				return
			if not hostile:
				_send_off(a, "walk_fast_01")
				a.busy = false
				b.busy = false
				b.until = Tracker.now() + 4.0
				_done(3.0)
				return
			if rng.randf() < .5:      # il sort un couteau : l'autre détale, il le poursuit
				a.act("couteau", false, 0.0, b)
				var m := _threaten(a, "couteau")
				a.hold = maxf(level.hold, .35)
				when(func(): return a.held.couteau.visible or m.outcome != "", func():
					if not b.down():
						b.scare(Tracker.now(), _way_out(b, a.position)))
			else:
				a.act("arme", false, 0.0, b)
				_threaten(a, "arme")
				after(.9, func(): if not b.down() and b.fear_at == INF: b.act("mains", false, 0.0, a))))

func _petard(_hostile: bool) -> void:
	var at := Vector3(rng.randf_range(-9, 9), .2, -rng.randf_range(14, 24))
	Ambiance.play("petard", at)
	for p in people:
		if p.visible and not p.down():
			p.startle(Tracker.now() + rng.randf_range(.12, .35))
	if rng.randf() < .5:
		after(rng.randf_range(.25, .9), func(): Ambiance.play("petard", at, -2.0))
	_done(rng.randf_range(4.0, 6.0))

## La lumière lâche. Quand elle revient, quelqu'un est là.
func _panne(hostile: bool) -> void:
	var t := Tracker.now()
	_dark_from = t
	_dark_to = t + rng.randf_range(5.0, 8.0)
	Ambiance.play("coupure")
	var p := _spare()
	var item: String = (["arme", "couteau"] if hostile else ["telephone", "mains"])[rng.randi() % 2]
	for i in 30:
		var s := ground.spot(rng, 4.0 if item != "couteau" else 7.0, 6.5 if item != "couteau" else 10.0, .8)
		if s == Vector3.INF or _crowded(s) or (item == "couteau" and not ground.opens_on_you(s)):
			continue
		var by := ground.exits.filter(func(e): return not e.close)
		by.sort_custom(func(a, b): return a.inside.distance_squared_to(s) < b.inside.distance_squared_to(s))
		if _come(p, by[0], s, Passant.WAITS[0], "walk_fast_01"):
			p.busy = true
			event.dist = _flat(s)
			when(func(): return (p.settled() and Tracker.now() > _dark_to + .4) or not p.visible, func():
				if not _still(p):
					return
				p.act(item, false)
				if hostile:
					_threaten(p, item)
				else:
					_resume(p, 4.5), 20.0)
			return
	_done(9.0)

## Vacille, s'éteint, puis revient en clignotant.
func _flicker(t: float) -> void:
	if _dark_from == INF:
		return
	var u := 1.0
	if t < _dark_from + .9:
		u = 1.0 if fmod((t - _dark_from) * 7.3, 1.0) > .45 else .25
	elif t < _dark_to:
		u = 0.0
	elif t < _dark_to + .7:
		if not has_meta("back"):
			set_meta("back", true)
			Ambiance.play("rallumage")
		u = 1.0 if fmod((t - _dark_to) * 5.1, 1.0) > .5 else .1
	else:
		remove_meta("back")
		_dark_from = INF
	_decor.dim(u)

## Quelqu'un arrive arme en main et tire sur les gens, puis sur vous.
func _fusillade(_hostile: bool) -> void:
	var p := _spare()
	for i in 30 if p else 0:
		var s := ground.spot(rng, 6.0, 10.0, .8)
		if s == Vector3.INF or _crowded(s):
			continue
		var by := ground.exits.filter(func(e): return not e.close and _flat(e.inside) > 5.0)
		by.sort_custom(func(a, b): return a.inside.distance_squared_to(s) < b.inside.distance_squared_to(s))
		var e: Dictionary = by[rng.randi() % mini(3, by.size())]
		if _come(p, e, s, Passant.WAITS[0], Personnage.JOG if _flat(e.inside) > 16.0 else "walk_fast_01"):
			p.carry("arme")
			var m := _threaten(p, "arme", 7)
			event.dist = _flat(s)
			when(func(): return p.settled() or m.outcome != "", func():
				if m.outcome != "":
					return
				p.act("arme", false, 0.0, _prey(p))
				m.next = Tracker.now() + maxf(level.fires[0] * .45, .7))
			return
	_arme(true)

func _retarget(m: Dictionary) -> void:
	if event and event.name == "fusillade":
		m.who.foe = _prey(m.who) if m.fired < 3 else null
		if m.who.foe == null and m.struck_at < 0:      # le temps de se tourner vers vous
			m.next += .5
	else:
		super(m)

## Quelqu'un fuit vers vous, poursuivi par un homme au couteau qui vous attaquera ensuite.
func _poursuite(_hostile: bool) -> void:
	var prey := _spare()
	var near := ground.exits.filter(func(e): return e.close)
	for e in _afar():
		for out in shuffled(near):
			var path := ground.leave_by(e.inside, out)
			if prey == null or path.is_empty() or not ground.opens_on_you(e.inside):
				continue
			path.push_front(e.inside)
			prey.stand(Passant.WAITS[0], e.out[-1], 0.0, rng)
			prey.rotation.y = atan2(path[0].x - prey.position.x, path[0].z - prey.position.z)
			prey.busy = true
			prey.scare(Tracker.now() - .2, path)
			Ambiance.play("cri_femme" if prey._sex == "f" else "cri_homme", prey.position + Vector3(0, 1.5, 0))
			event.dist = _flat(e.inside)
			after(1.0, func():
				var p := _spare()
				if p == null:
					_done(2.0)
					return
				var behind := path.duplicate()      # il la suit, puis se retourne contre vous
				behind.push_front(e.out[-1])
				p.walk(Personnage.JOG, behind, Passant.WAITS[0], rng)
				p.hurry(1.25)
				p.carry("couteau")
				var m := _threaten(p, "couteau")
				when(func(): return m.outcome != "" or p.settled() or (_flat(p.position) < 8.0 and ground.opens_on_you(p.position)), func():
					if m.outcome == "":
						p.act("couteau")))
			return
	_couteau(true)

## Deux personnes arrivent ensemble. L'une sort une arme ; l'autre lève les mains, ou s'arme à son tour au niveau Réel.
func _duo(hostile: bool) -> void:
	_together(4.8, 7.5, 1.3, func(a, b):
		if not hostile:
			a.act("telephone", rng.randf() < .5)
			after(1.5, func(): if _still(b): _send_off(b); b.busy = false)
			_resume(a, 5.0)
			return
		a.act("arme", _doubts())
		_threaten(a, "arme")
		if Session.level == "reel" and rng.randf() < .5:
			b.act("arme", false, rng.randf_range(1.0, 2.0))
			_threaten(b, "arme")
		else:
			b.act("mains", false, a.pause + .7))

## Fait venir deux personnes côte à côte, à « gap » mètres l'une de l'autre, puis appelle do(a, b).
func _together(near: float, far: float, gap: float, do: Callable) -> void:
	var a := _spare()
	for i in 40 if a else 0:
		var s := ground.spot(rng, near, far, .4 + gap / 2)
		var side := Vector3(gap / 2, 0, 0).rotated(Vector3.UP, rng.randf_range(-.6, .6))      # rarement alignés face au tireur
		if s == Vector3.INF or _crowded(s, null, gap / 2 + .7) or not ground.clear(s - side, s + side):
			continue
		var by := ground.exits.filter(func(e): return not e.close)
		by.sort_custom(func(p, q): return p.inside.distance_squared_to(s) < q.inside.distance_squared_to(s))
		var e: Dictionary = by[rng.randi() % mini(2, by.size())]
		var ends := [s - side, s + side]
		if (ends[0] as Vector3).distance_to(e.inside) < (ends[1] as Vector3).distance_to(e.inside):      # le premier va le plus loin
			ends.reverse()
		if not _come(a, e, ends[0], Passant.WAITS[0]):
			continue
		a.busy = true
		event.dist = _flat(s)
		after(.9, func():
			var b := _spare()
			if b == null or not _come(b, e, ends[1], Passant.WAITS[0]):
				_done(1.0)
				return
			b.busy = true
			when(func(): return (a.settled() and b.settled()) or not a.visible or not b.visible, func():
				if _still(a) and _still(b):
					do.call(a, b)))
		return
	_retry(func(): _together(near, far, gap, do))

## Quelqu'un s'effondre tout seul.
func _malaise(_hostile: bool) -> void:
	_someone(4.0, 10.0, func(p):
		after(.6, func():
			if _still(p):
				p.fall(Tracker.now(), "genoux")
				_done(6.0)))
