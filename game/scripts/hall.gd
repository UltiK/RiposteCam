class_name Hall
extends SceneVivante
## Des tirs viennent d'éclater dans un hall d'aéroport. Des gens se terrent, d'autres accourent de tous côtés ; parmi eux, parfois, un
## agresseur. Chaque situation commence et finit par un noir, qui dit ce qu'il en était.

const FIELD := 36.0        # degrés, champ vertical au moins : le lieu se regarde en large
const COUNT := 8
const HOSTILE := 5         # situations où quelqu'un est armé
## Ce que fait celui dont il faut juger ; rien : tous ne font que fuir. Libellés du bilan.
const KINDS := {"main": "Agresseur, arme à la main", "cachee": "Agresseur, arme cachée", "telephone": "Quelqu'un sort un téléphone",
	"mains": "Quelqu'un lève les mains", "rien": "Des gens qui fuient"}
const FOES := ["main", "main", "cachee"]
const DECOYS := ["telephone", "mains", "rien"]
const ARRIVALS := [3, 5]
const HIDDEN := [2, 3]     # personnes déjà terrées
const STUCK := 40.0        # s, une situation ne dure jamais plus
const READ := 1.6          # s, le temps de lire le verdict

var scene := {}            # situation en cours, voir _begin
var _deck: Array = []
var _started := Tracker.now()

func _where() -> String:
	return "hall"

func _ready() -> void:
	intro = "Des tirs dans le hall. Arrêtez l'agresseur, épargnez les autres"
	count = COUNT
	fires = [2.0, 2.8]
	_open(_fit(clampf(real_fov(), FIELD, 60.0)), DEPTH, Vector2(1.05, 6.0))
	calm = false      # personne ne se promène
	_deck = _draw_kinds()
	_stage()
	after(5.0, _begin)

func _draw_kinds() -> Array:
	var foes := range(HOSTILE).map(func(i): return FOES[i % FOES.size()])
	var others := range(COUNT - HOSTILE).map(func(i): return DECOYS[i % DECOYS.size()])
	return shuffled(foes + others)

# --- déroulement --------------------------------------------------------------------

## Écran noir : ceux qui se terrent déjà, contre un comptoir, un distributeur ou la verrière.
func _stage() -> void:
	for p in people:
		p.leave()
	threats.clear()
	_agenda.clear()
	for i in rng.randi_range(HIDDEN[0], HIDDEN[1]):
		var s := _nook()
		if s != Vector3.INF:
			_spare().cower(s, rng.randf() * TAU, rng)

## Coin libre où se terrer, le plus près possible d'un obstacle. INF s'il n'y en a pas.
func _nook() -> Vector3:
	var best := Vector3.INF
	var most := -1
	for i in 10:
		var s := ground.spot(rng, 5.5, 13.0)
		if s == Vector3.INF or _crowded(s, null, 1.4):
			continue
		var walls := range(8).filter(func(k): return not ground.open(s + Vector3(1.1, 0, 0).rotated(Vector3.UP, k * TAU / 8))).size()
		if walls > most:
			best = s
			most = walls
	return best

func _begin() -> void:
	var t := Tracker.now()
	var kind: String = _deck[rounds.size()]
	scene = {"kind": kind, "hostile": kind in FOES, "t": t, "end": INF, "hurt": 0, "stray": 0, "taken": taken, "victims": victims, "dist": 0.0,
		"left": rng.randi_range(ARRIVALS[0], ARRIVALS[1]), "acts": kind != "rien", "gates": []}
	Ambiance.play("tirs_loin", Vector3(rng.randf_range(-8, 8), 0, -20))
	if rng.randf() < .5:
		after(.8, func(): Ambiance.play("panique", Vector3(rng.randf_range(-6, 6), 0, -12), -4.0))
	var special: int = rng.randi_range(0, scene.left - 2) if scene.acts else -1      # jamais le dernier : il n'arrive pas seul
	var at := rng.randf_range(.6, 1.6)
	for i in scene.left:
		after(at, func():
			if scene.is_empty():      # l'agresseur a été arrêté avant que tout le monde soit entré
				return
			scene.left -= 1
			if i == special:
				_special()
			else:
				_runner())
		at += rng.randf_range(.3, 1.5)

func _direct(t: float) -> void:
	if scene.is_empty():
		return
	if scene.hostile:
		if threats and threats.all(func(m): return m.outcome != ""):
			scene.end = minf(scene.end, threats.map(func(m): return m.end).max() + FALL_TIME)
	elif scene.end == INF and scene.left == 0 and not scene.acts and not people.any(func(p): return p.visible and not p.down() and not p.settled()):
		scene.end = t + 1.2
	if t > scene.t + STUCK:
		scene.end = t
	if t >= scene.end:
		_finish()

func _finish() -> void:
	var r := _account(scene, threats)
	r.merge({"event": KINDS[scene.kind], "clock": str(rounds.size() + 1), "hostile": scene.hostile, "lasts": Tracker.now() - scene.t})
	rounds.append(r)
	scene = {}
	_veil_to = 1.0
	_veil_text = verdict(r)
	_veil_more = "Situation %d sur %d" % [rounds.size(), count]
	when(func(): return _veil >= 1.0, func():
		if rounds.size() == count:
			Session.store(_result())
			after(READ, func(): goto.emit("debrief", {}))
			return
		after(READ, func():
			_stage()
			after(1.2, func():
				_veil_to = 0.0
				_begin())), 3.0)

## Ce qu'il en était, en une phrase.
static func verdict(r: Dictionary) -> String:
	if r.bystanders > 0:
		return "Civil touché : faute grave"
	match r.outcome:
		"touchée": return "Agresseur arrêté" + (" en %s s" % num(r.stop_s) if r.stop_s != null else "")
		"tardive": return "Agresseur arrêté trop tard : " + ("un civil est touché" if r.victims > 0 else "il vous a touché")
		"échappée": return "L'agresseur n'a pas été arrêté"
		"anticipé": return "Tir avant que l'arme soit visible"
		"pour rien": return "Personne n'était armé : tir inutile"
	return "Personne n'était armé : bien jugé"

func _mistake(_who: Acteur) -> void:
	if scene:
		scene.hurt += 1
		if not scene.hostile:
			scene.end = minf(scene.end, Tracker.now() + FALL_TIME)

func _stray() -> void:
	if scene:
		scene.stray += 1

func _struck() -> void:
	Ambiance.play("touche")

func _result() -> Dictionary:
	return {"mode": "hall", "version": 1, "place": place, "rounds": rounds, "duration_s": roundi(Tracker.now() - _started)}

func _hud() -> void:
	if rounds.is_empty() and scene.is_empty():
		_brief()

# --- arrivées -----------------------------------------------------------------------

## Côté par où l'on entre : gauche, droite, ou chacun des passages du fond.
func _gate(e: Dictionary) -> String:
	return "fond %.0f" % e.inside.x if e.side == 0 else ("gauche" if e.side < 0 else "droite")

## Entrées au hasard, celles des côtés qui n'ont pas encore servi d'abord.
func _entries() -> Array:
	var fresh := []
	var used := []
	var seen := []
	for e in shuffled(ground.exits.filter(func(q): return not q.close)):
		if _gate(e) in scene.gates or _gate(e) in seen:
			used.append(e)
		else:
			fresh.append(e)
			seen.append(_gate(e))
	return fresh + used

## Quelqu'un accourt : il se terre dans un coin, ou traverse et disparaît.
func _runner() -> void:
	var p := _spare()
	for e in _entries().slice(0, 6) if p else []:
		var hides := rng.randf() < .45
		var path: Array[Vector3] = []
		if hides:
			var s := _nook()
			if s != Vector3.INF and s.distance_to(e.inside) > 2.0:
				path = ground.come_by(e, s)
		else:
			for out in shuffled(ground.exits):
				if _gate(out) != _gate(e):
					path = ground.leave_by(e.inside, out)
					if not path.is_empty():
						path = _from_outside(e, path)
						break
		if path.size() < 2:
			continue
		scene.gates.append(_gate(e))
		p.burst_in(path, hides, rng)
		if rng.randf() < .35:
			Ambiance.play("cri_femme" if p._sex == "f" else "cri_homme", p.position + Vector3(0, 1.5, 0), -3.0)
		return

func _from_outside(e: Dictionary, path: Array[Vector3]) -> Array[Vector3]:
	path.push_front(e.inside)
	for q in e.out:
		path.push_front(q)
	return path

## Celui dont il faut juger : il entre d'un bon pas, s'arrête face au tireur et agit.
func _special() -> void:
	var p := _spare()
	var s: Dictionary = scene
	for e in _entries() if p else []:
		for i in 6:
			var at := ground.spot(rng, 5.0, 10.0, .9)
			if at == Vector3.INF or _crowded(at) or at.distance_to(e.inside) < 1.5:
				continue
			if not _come(p, e, at, Passant.WAITS[0], Personnage.JOG if rng.randf() < .6 else "walk_fast_01"):
				continue
			p.busy = true
			s.gates.append(_gate(e))
			s.dist = _flat(at)
			if s.hostile:
				_attack(p, s.kind == "main")
			else:
				when(func(): return p.settled() or not p.visible or p.down(), func(): _decoy(p, s))
			return
	after(.5, func(): if is_same(scene, s): _special())

## L'agresseur. Il vise d'abord quelqu'un d'autre, ou vous.
func _attack(p: Acteur, bare: bool) -> void:
	if bare:
		p.carry("arme")
	var m := _threaten(p, "arme")
	when(func(): return p.settled() or m.outcome != "", func():
		if m.outcome != "" or p.down():
			return
		p.act("arme", not bare and rng.randf() < .4, 0.0, _prey(p) if rng.randf() < .4 else null)
		if bare:
			m.next = Tracker.now() + maxf(fires[0] * .45, .7))

## Un geste sans danger, puis il se met à l'abri.
func _decoy(p: Acteur, s: Dictionary) -> void:
	if p.visible and not p.down() and p.fear_at == INF:
		p.act(s.kind, rng.randf() < .5)
	after(rng.randf_range(3.0, 4.5), func():
		s.acts = false
		if p.visible and not p.down() and p.fear_at == INF:
			p.scare(Tracker.now(), _way_out(p, Vector3.ZERO)))
