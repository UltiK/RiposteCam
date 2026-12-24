class_name Hall
extends SceneVivante
## Un hall d'aéroport. Panique : des gens se terrent, d'autres accourent de tous côtés ; parmi eux, parfois, un agresseur. Prise d'otage :
## un homme armé se cache derrière quelqu'un, voir Prise. Chaque situation commence et finit par un noir, qui dit ce qu'il en était.

const FIELD := 36.0        # degrés, champ vertical au moins : le lieu se regarde en large
const COUNT := 8
const MODES := {"foule": "Panique", "otage": "Prise d'otage", "melange": "Les deux"}
const DECKS := {"foule": ["main", "main", "main", "cachee", "cachee", "telephone", "mains", "rien"],
	"otage": ["tire", "tire", "tire", "tire", "libre", "libre", "rend", "rend"],
	"melange": ["main", "cachee", "telephone", "rien", "tire", "tire", "libre", "rend"]}
## Ce que fait celui dont il faut juger ; rien : tous ne font que fuir. Libellés du bilan.
const KINDS := {"main": "Agresseur, arme à la main", "cachee": "Agresseur, arme cachée", "telephone": "Quelqu'un sort un téléphone",
	"mains": "Quelqu'un lève les mains", "rien": "Des gens qui fuient", "tire": "Prise d'otage", "libre": "Prise d'otage : il s'échappe",
	"rend": "Prise d'otage : il se rend"}
const FOES := ["main", "cachee", "tire", "libre", "rend"]
const ARRIVALS := [3, 5]
const HIDDEN := [2, 3]     # personnes déjà terrées
const STUCK := 40.0        # s, une situation ne dure jamais plus
const READ := 1.6          # s, le temps de lire le verdict
const HELD := [4.3, 6.2]   # m, de l'agresseur qui tient un otage
const GIVEN := .6          # s : tirer plus tard sur quelqu'un qui se rend est une faute

var scene := {}            # situation en cours, voir _begin
var prise: Prise           # nul sans otage
var _deck: Array = []
var _fired := 0            # tirs déjà vus par la prise d'otage
var _started := Tracker.now()

func _where() -> String:
	return "hall"

func _ready() -> void:
	intro = {"foule": "Des tirs dans le hall. Arrêtez l'agresseur, épargnez les autres",
		"otage": "Un agresseur tient un otage. Ne tirez que si vous êtes sûr"}.get(Session.hall, "Des tirs dans le hall, parfois un otage. Épargnez les innocents")
	count = COUNT
	fires = [2.0, 2.8]
	_open(_fit(clampf(real_fov(), FIELD, 60.0)), DEPTH, Vector2(1.05, 6.0))
	calm = false      # personne ne se promène
	_deck = shuffled(DECKS[Session.hall])
	_stage()
	after(5.0, _begin)

# --- déroulement --------------------------------------------------------------------

## Écran noir : ceux qui se terrent déjà, contre un comptoir, un distributeur ou la verrière.
func _stage() -> void:
	for p in people:
		p.leave()
	threats.clear()
	_agenda.clear()
	prise = null
	if _deck[rounds.size()] in Prise.ENDS:
		_seize(_deck[rounds.size()])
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
	if prise:
		scene.dist = _flat(prise.foe.position)
		scene.left = 0
		prise.begin(t)
		if rng.randf() < .5:      # quelqu'un traverse pendant ce temps
			after(rng.randf_range(2.0, 9.0), func(): if not scene.is_empty(): _runner())
		return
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
	if prise:
		_follow(t)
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
	if prise:
		r.shots -= int(scene.get("executed", false))      # déjà compté parmi les tirs sur l'agresseur
		r.merge({"hostage": true, "openings": prise.openings, "margin_cm": scene.get("margin"), "captive_hit": scene.get("captive", false), "after_surrender": scene.get("executed", false)})
	rounds.append(r)
	scene = {}
	_veil_to = 1.0
	_veil_text = verdict(r)
	_veil_more = "Situation %d sur %d" % [rounds.size(), count] + (". Balle à %s cm de l'otage" % num(r.margin_cm, 0) if r.get("margin_cm") != null and r.bystanders == 0 else "")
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
	if r.get("after_surrender"):
		return "Il s'était rendu : faute grave"
	if r.bystanders > 0:
		return ("Otage touché" if r.get("captive_hit") else "Civil touché") + " : faute grave"
	match r.outcome:
		"rendu": return "Il s'est rendu : bien jugé"
		"touchée" when r.get("hostage"): return "Agresseur arrêté, otage sain et sauf"
		"touchée": return "Agresseur arrêté" + (" en %s s" % num(r.stop_s) if r.stop_s != null else "")
		"tardive": return "Agresseur arrêté trop tard : " + ("un civil est touché" if r.victims > 0 else "il vous a touché")
		"échappée": return "L'agresseur n'a pas été arrêté"
		"anticipé": return "Tir avant que l'arme soit visible"
		"pour rien": return "Personne n'était armé : tir inutile"
	return "Personne n'était armé : bien jugé"

func _mistake(who: Acteur) -> void:
	if scene:
		scene.hurt += 1
		if prise and who == prise.captive:
			scene.captive = true
			scene.end = minf(scene.end, Tracker.now() + FALL_TIME)
		if not scene.hostile:
			scene.end = minf(scene.end, Tracker.now() + FALL_TIME)

func _stray() -> void:
	if scene:
		scene.stray += 1

func _struck() -> void:
	Ambiance.play("touche")

func _result() -> Dictionary:
	return {"mode": "hall", "version": 2, "kind": Session.hall, "place": place, "rounds": rounds, "duration_s": roundi(Tracker.now() - _started)}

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

# --- prise d'otage ------------------------------------------------------------------

## Met en place l'agresseur et son otage, de tailles assez proches pour que l'un cache l'autre.
func _seize(kind: String) -> void:
	var at := Vector3.INF
	while at == Vector3.INF or not ground.open(at * 1.12):
		at = ground.spot(rng, HELD[0], HELD[1], 1.2)
	var pairs := []
	for a in people:
		for b in people:
			var over := Prise.tall(a) - Prise.tall(b)
			if a != b and over < .10 and over > -.12 and not (a._sex == "f" and b._sex == "m"):      # bras trop courts pour des épaules larges
				pairs.append([a, b])
	var two: Array = pairs[rng.randi() % pairs.size()]
	prise = Prise.new(two[0], two[1], at, kind, rng, ground.open)
	var m := _threaten(prise.foe, "arme", 3)
	m.hostage = true
	_fired = 0
	prise.aimed.connect(func(): m.next = Tracker.now() + rng.randf_range(1.0, 1.5))
	prise.broke.connect(func():
		_let_run()
		prise.foe.act("arme")
		m.next = Tracker.now() + rng.randf_range(1.6, 2.2))
	prise.gave_up.connect(func():
		_let_run()
		_settle(m, "rendu", Tracker.now())
		m.end += 1.0)

## L'otage est libre : il court se mettre à l'abri.
func _let_run() -> void:
	var p := prise.captive
	if p.visible and not p.down() and p.fear_at == INF:
		p.scare(Tracker.now() - .2, _nearest_way(p))

func _follow(t: float) -> void:
	var m := _role(prise.foe)
	prise.step(t, m.shots.size() > _fired and m.outcome == "")
	_fired = m.shots.size()
	if prise.captive.stance.is_valid() and not prise.foe.stance.is_valid() or m.outcome in ["touchée", "tardive"]:      # arrêté, ou parti
		_let_run()
	elif prise.foe.stance.is_valid() and (prise.captive.down() or prise.foe.kneel_at < INF):      # il ne tient plus personne : il n'a plus que son arme
		_let_run()
		prise.foe.pressed = 0
		prise.foe.loosen()
		prise.foe.act("arme")
		m.next = t + 1.2

## Une balle qui croise la silhouette de l'otage est pour lui, même si le bras qui le tient est devant.
func _first_hit(dir: Vector3, t: float) -> Dictionary:
	var got := super(dir, t)
	if prise and got and got.who == prise.foe and prise.captive.visible and prise.captive.grazed(_decor.eye, dir):
		var h := prise.captive.hit(_decor.eye, dir, t)
		if h and (prise.held() or h.dist < got.h.dist):
			return {"who": prise.captive, "h": h}
	return got

func _on_shot(s: Dictionary) -> void:
	if s.valid and prise and prise.held() and not scene.is_empty():      # à combien la balle est passée de l'otage
		var cm := 100.0 * prise.captive.clearance(_decor.eye, ray(s.pos), s.time)
		scene.margin = minf(scene.get("margin", INF), snappedf(cm, .1))
	super(s)

func _hit_threat(m: Dictionary, s: Dictionary, h: Dictionary, t: float) -> void:
	var over: bool = m.outcome == "rendu"
	super(m, s, h, t)
	if over and scene:
		if s.time > m.who.quit_at + GIVEN:
			scene.hurt += 1
			scene.executed = true
			m.who.fall(t)
		else:      # la balle était déjà partie, ou presque
			m.outcome = "touchée"
	elif m.has("hostage") and prise.open_at > 0.0 and s.time >= prise.open_at:      # le temps compte depuis qu'il s'est découvert
		if m.outcome == "touchée":
			m.stop = s.time - prise.open_at
		if m.shots.size() == 1:
			m.reaction = s.time - prise.open_at
