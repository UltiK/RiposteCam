class_name SceneVivante
extends Stand3D
## Socle des scènes continues : des gens vont et viennent, et plusieurs menaces peuvent agir à la fois, contre le tireur ou contre
## d'autres. Les modes décident de ce qui arrive : _direct à chaque image, _over quand une menace est réglée.

const FOV := 32.0
## D'autres que ceux de Stand3D et de Passants, pour les scènes continues.
const MORE := ["male_adult_07", "male_adult_10", "male_adult_13", "male_adult_16", "male_adult_20", "female_adult_03", "female_adult_07"]
const DEPTH := 20.0        # m, mur du fond du sous-sol
const CROWD := {"sous_sol": [1, 2], "parking": [2, 3], "ruelle": [2, 3], "gare": [4, 5], "boite": [4, 6]}      # passants à la fois
const WAITS := ["idle_neutral_01", "idle_waiting_01", "idle_waiting_02", "idle_look_around_01", Passant.TEXTING, Passant.CALLING]
const AGAIN := .95         # s, entre deux coups de couteau
const STABS := 3           # coups de couteau portés au tireur, puis il s'enfuit
const FALL_TIME := 2.6     # s, le temps de voir quelqu'un tomber
const SALVOS := 3          # à genoux, un tireur recommence, puis il n'a plus de balles
const RANK := ["rendu", "touchée", "anticipé", "tardive", "échappée"]      # de la meilleure issue à la pire
const PLAIN := 14.0        # m : au-delà, une arme est trop petite à l'écran pour qu'on compte le temps de réaction

var people: Array[Acteur] = []           # tous, à vue ou non
var ground: Terrain
var threats: Array[Dictionary] = []      # menaces de la scène, réglées ou non ; voir _threaten
var fires := [1.9, 2.7]                  # s entre l'arme visible et son premier tir
var hits := 2                            # impacts au thorax nécessaires, au plus
var stabs := STABS
var calm := true                         # faux après une détonation, jusqu'à la scène suivante
var wanted := 3                          # passants à vue
var taken := 0                           # coups reçus par le tireur
var victims := 0                         # personnes touchées par les agresseurs
var hurt := 0                            # personnes sans arme touchées par le tireur
var _hurt_at := -10.0
var _agenda: Array[Dictionary] = []
var _next_in := 0.0
var _veil := 0.0                         # noir entre deux scènes
var _veil_to := 0.0
var _veil_text := ""
var _veil_more := ""                     # ligne plus petite, au-dessous

## Personnages chargés : tous peuvent passer, tous peuvent être dangereux.
func _cast_size() -> int:
	return 10

func _players() -> Array:
	return shuffled(PEOPLE + Passants.PEOPLE + MORE).slice(0, _cast_size())

func _fill(_back: float) -> void:
	ground = Terrain.new(_decor, _tan * _aspect())
	var cast := _players()
	Personnage.fetch(cast)
	for id in cast:
		var p := Acteur.new()
		add_child(p)
		p.you = _decor.eye
		p.prepare(id, rng.randf_range(.95, 1.0), [Personnage.LIMP, Personnage.BACK])
		people.append(p)
	Tracker.bang.connect(func(): alarm(Vector3.ZERO))

func _present() -> Array:
	var r := people.filter(func(p): return p.visible)
	r.sort_custom(func(a, b): return a.position.length_squared() < b.position.length_squared())      # les ombres vont aux plus proches
	return r

func _process(delta: float) -> void:
	queue_redraw()
	var t := Tracker.now()
	_veil = move_toward(_veil, _veil_to, delta / .6)
	if magazine:
		magazine.idle = _veil > .4
	_light(delta)
	_run_agenda(t)
	for m in threats:
		if m.outcome == "":
			_watch(m, t)
	_spread(delta)
	if calm:
		_go_on(t)
	_direct(t)

# --- à redéfinir --------------------------------------------------------------------

func _direct(_t: float) -> void:
	pass

## Une menace vient d'être réglée : arrêtée, partie, ou touchée trop tôt.
func _over(_m: Dictionary) -> void:
	pass

## Le tireur vient de toucher quelqu'un qui ne menaçait personne.
func _mistake(_who: Acteur) -> void:
	pass

## Le tireur vient d'être touché.
func _struck() -> void:
	pass

# --- agenda -------------------------------------------------------------------------

func after(delay: float, do: Callable) -> void:
	when(Callable(), do, delay)

## Fait quelque chose dès que la condition est vraie, et au plus tard après « limit » secondes.
func when(cond: Callable, do: Callable, limit := 25.0) -> void:
	_agenda.append({"at": Tracker.now() + limit, "cond": cond, "do": do})

func _run_agenda(t: float) -> void:
	var i := 0
	while i < _agenda.size():
		var a := _agenda[i]
		if t >= a.at or (a.cond.is_valid() and a.cond.call()):
			_agenda.remove_at(i)
			a.do.call()
		else:
			i += 1

## Fondu au noir, un mot à l'écran, puis une nouvelle scène.
func cut(words: String, do: Callable) -> void:
	_veil_to = 1.0
	_veil_text = words
	when(func(): return _veil >= 1.0, func():
		do.call()
		after(1.4, func(): _veil_to = 0.0), 3.0)

# --- la vie du lieu -----------------------------------------------------------------

func _flat(p: Vector3) -> float:
	return Vector2(p.x, p.z).length()

## Vrai si ce point du monde est dans l'image et que le décor ne le cache pas.
func _shows(p: Vector3) -> bool:
	var to := p - _decor.eye
	var q := _cam.basis.inverse() * to
	return q.z < 0.0 and absf(q.x) < -q.z * _tan * _aspect() and absf(q.y) < -q.z * _tan and _decor.reach(to) > to.length() - .15

## Vrai si quelqu'un d'autre se tient tout près de là.
func _crowded(at: Vector3, but: Acteur = null, gap := 1.1) -> bool:
	return people.any(func(p): return p != but and p.visible and p.position.distance_to(at) < gap)

## Quelqu'un hors de la scène ; nul s'ils sont tous là.
func _spare() -> Acteur:
	var r := people.filter(func(p): return not p.visible)
	return r[rng.randi() % r.size()] if r else null

func _an_exit(close := false) -> Dictionary:
	var r := ground.exits.filter(func(e): return close or not e.close)
	return r[rng.randi() % r.size()]

## Fait venir quelqu'un par une sortie jusqu'à un endroit ; faux si l'endroit est inaccessible.
func _come(p: Acteur, e: Dictionary, to: Vector3, then: String, gait := "walk_neutral_01") -> bool:
	var path := ground.come_by(e, to)
	if path.is_empty():
		return false
	if Terrain.length(path[0], path) > 14.0 and gait != Personnage.JOG:      # de loin, d'un bon pas
		gait = "walk_fast_01"
	p.walk(gait, path, then, rng)
	return true

## Un passant de plus : il traverse, ou s'arrête un moment.
func _bring() -> void:
	var p := _spare()
	if p == null:
		return
	var gait: String = Passants.WALKS[rng.randi() % Passants.WALKS.size()]
	for i in 8:
		var a := _an_exit()
		var b := _an_exit(rng.randf() < .3)
		if rng.randf() < .5:
			var path := ground.leave_by(a.inside, b)
			if is_same(a, b) or path.is_empty() or (a.side == b.side and a.side != 0):
				continue
			path.push_front(a.inside)
			for q in a.out:
				path.push_front(q)
			p.walk(gait, path, "", rng)
			return
		var s := ground.spot(rng, 6.5, 15.0)
		if s != Vector3.INF and not _crowded(s) and _come(p, a, s, WAITS[rng.randi() % WAITS.size()], gait):
			p.until = Tracker.now() + 12.0 + rng.randf_range(6.0, 18.0)
			return

## Fait repartir quelqu'un par la sortie la plus commode, au hasard des trois plus proches.
func _send_off(p: Acteur, gait := "walk_neutral_01") -> void:
	var near := ground.exits.filter(func(e): return not e.close)
	near.sort_custom(func(a, b): return a.inside.distance_squared_to(p.position) < b.inside.distance_squared_to(p.position))
	for e in shuffled(near.slice(0, 3)) + near.slice(3):
		var path := ground.leave_by(p.position, e)
		if not path.is_empty():
			p.until = INF
			p.go(path, "", gait)
			return

func _crowd_size() -> int:
	return rng.randi_range(CROWD[place][0], CROWD[place][1])

## Nouvelle scène, écran noir ou avant le début : le lieu vit déjà.
func _stage() -> void:
	for p in people:
		p.leave()
	threats.clear()
	_agenda.clear()
	calm = true
	var n := _crowd_size()
	wanted = n
	_next_in = Tracker.now() + rng.randf_range(2.0, 5.0)
	if n >= 4 and rng.randf() < .7:
		_chat()
		n -= 2
	for i in n:
		_place(_spare())

func _place(p: Acteur) -> void:
	for i in 12:
		var s := ground.spot(rng, 6.0, 16.0)
		if s == Vector3.INF or _crowded(s, p):
			continue
		if rng.randf() < .45:
			p.stand(WAITS[rng.randi() % WAITS.size()], s, rng.randf() * TAU, rng)
			p.until = Tracker.now() + rng.randf_range(5.0, 25.0)
			return
		var path := ground.leave_by(s, _an_exit())
		if not path.is_empty():
			path.push_front(s)
			p.walk(Passants.WALKS[rng.randi() % Passants.WALKS.size()], path, "", rng)
			return

## Deux personnes déjà en conversation.
func _chat() -> void:
	for i in 12:
		var s := ground.spot(rng, 7.0, 14.0)
		var gap := Vector3(.55, 0, 0).rotated(Vector3.UP, rng.randf() * TAU)
		if s != Vector3.INF and not _crowded(s, null, 1.6) and ground.open(s + gap) and ground.open(s - gap):
			var a := _spare()
			a.stand(Passant.TALKING, s - gap, atan2(gap.x, gap.z), rng)
			var b := _spare()
			b.stand(Passant.LISTENING, s + gap, atan2(-gap.x, -gap.z), rng)
			for p in [a, b]:
				p.until = Tracker.now() + rng.randf_range(12.0, 40.0)
			return

## Les uns repartent, d'autres arrivent.
func _go_on(t: float) -> void:
	var here := 0
	for p in people:
		if p.visible and not p.busy and not p.down():
			here += 1
			if t > p.until and p.settled():
				_send_off(p)
	if t > _next_in:
		_next_in = t + rng.randf_range(1.5, 4.5)
		if here < wanted:
			_bring()

## Personne ne se traverse : ceux qui se croisent s'écartent un peu.
func _spread(delta: float) -> void:
	var here := people.filter(func(p): return p.visible and not p.down() and not p.stance.is_valid())
	for i in here.size():
		for k in i:
			var gap: Vector3 = here[i].position - here[k].position
			var far := gap.length()
			if far > .01 and far < .75:
				gap *= (.75 - far) / far * 3.0 * delta
				for q in [[here[i], gap], [here[k], -gap]]:
					if not q[0].acting and (q[0].going > .2 or here[i].going + here[k].going < .2) and ground.open(q[0].position + q[1]):
						q[0].position += q[1]

## Détonation : ceux qui ne menacent personne sursautent, puis s'enfuient loin du danger ou s'accroupissent.
func alarm(danger: Vector3) -> void:
	calm = false
	for p in people:
		if p.visible and not p.down() and _role(p).is_empty() and not p.stance.is_valid() and not p.steady:
			p.scare(Tracker.now() + rng.randf_range(.2, .8), _way_out(p, danger))

## Chemin de fuite ; vide pour ceux qui s'accroupiront.
func _way_out(p: Acteur, danger: Vector3) -> Array[Vector3]:
	var best: Array[Vector3] = []
	if rng.randf() > Passants.FLEE + .15:
		return best
	var least := INF
	for e in ground.exits:
		var to: Vector3 = e.inside - p.position
		var toward := to.normalized().dot((danger - p.position).normalized())      # on ne court pas vers le danger
		var cost := to.length() * (1.0 + 1.5 * maxf(toward, 0.0)) * rng.randf_range(.8, 1.2)
		if cost < least:
			var path := ground.leave_by(p.position, e)
			if not path.is_empty():
				best = path
				least = cost
	return best

# --- menaces ------------------------------------------------------------------------

## « p » devient une menace. Il doit déjà avoir commencé son geste, ou porter son arme.
func _threaten(p: Acteur, item: String, burst := 4) -> Dictionary:
	p.busy = true
	p.resist = mini(_resistance(), hits)
	var m := _part(item, p.hesitates, _flat(p.position), Tracker.now())
	m.merge({"who": p, "next": INF, "fires_in": rng.randf_range(fires[0], fires[1]), "fired": 0, "burst": burst, "harm": 0, "spent": false, "salvos": 0, "far": false})
	threats.append(m)
	return m

## Rôle menaçant de quelqu'un, vide s'il n'en a pas.
func _role(p: Acteur) -> Dictionary:
	for m in threats:
		if m.who == p:
			return m
	return {}

func active() -> Array[Dictionary]:
	return threats.filter(func(m): return m.outcome == "")

## Suit une menace : quand son arme se voit, quand il tire ou frappe, quand il s'en va.
func _watch(m: Dictionary, t: float) -> void:
	var p: Acteur = m.who
	if not p.visible:      # il est parti
		_settle(m, "échappée", t)
		return
	if p.down():
		return
	# Test exact mais coûteux : une personne à la fois, au plus toutes les 12 ms.
	if m.seen < 0 and p.held[m.item].visible and t - _checked > .012 and _flat(p.position) < PLAIN and _shows(p.held[m.item].global_position):
		_checked = t
		if p.exposed(_decor.eye):
			m.seen = t
			m.dist = _flat(p.position)
	if not p.acting or m.spent:
		return
	if m.item == "arme":
		if m.next == INF:
			if m.seen > 0 and p.act_at < INF:
				m.next = maxf(m.seen + m.fires_in, p.done_at())
			elif p.act_at < INF and t > p.done_at() + 2.5:      # caché derrière quelqu'un, il tire quand même
				m.next = t
		elif t >= m.next:
			_pull(m, t)
	else:
		if p.foe and not p.foe.visible:      # sa victime est hors de portée : au tireur
			p.foe = null
		if _flat(p.position - p.goal) <= Personnage.CONTACT + .02 and (m.next == INF or t >= m.next):
			_stab(m, t)

func _pull(m: Dictionary, t: float) -> void:
	var p: Acteur = m.who
	m.fired += 1
	if p.foe == null:
		_fire(p, _decor.eye)
		_reach_you(m, t)
	else:
		var at := p.foe.chest() + Vector3(rng.randf_range(-.12, .12), rng.randf_range(-.1, .1), rng.randf_range(-.12, .12))
		_fire(p, at)
		_hit_other(m, p.muzzle(), (at - p.muzzle()).normalized(), t)
	alarm(p.position)
	m.next = t + rng.randf_range(.7, 1.3)
	if m.fired >= m.burst:
		m.spent = true
		after(.5, func(): _get_away(m))
	else:
		_retarget(m)

func _stab(m: Dictionary, t: float) -> void:
	var p: Acteur = m.who
	m.fired += 1
	m.next = t + AGAIN
	if p.foe == null:
		_reach_you(m, t)
		if m.fired >= stabs:
			m.spent = true
			_get_away(m)
		else:
			p.step_back()
	else:
		_hit_other(m, p.position + Vector3(0, 1.3, 0), (p.foe.position - p.position).normalized(), t)
		p.foe = null      # au tireur, maintenant
		p.velocity = 0.0

## Prochaine victime d'un tireur : la personne sans arme debout la plus proche de lui ; nul s'il ne reste personne.
func _prey(p: Acteur) -> Acteur:
	var near := people.filter(func(q): return q != p and q.visible and not q.down() and _role(q).is_empty() and q.position.distance_to(p.position) < 9.0)
	near.sort_custom(func(a, b): return a.position.distance_squared_to(p.position) < b.position.distance_squared_to(p.position))
	return near[0] if near else null

## Choisit la cible suivante. Par défaut, il garde la même tant qu'elle tient debout.
func _retarget(m: Dictionary) -> void:
	if m.who.foe and (m.who.foe.down() or not m.who.foe.visible):
		m.who.foe = null

## Le coup d'un agresseur part vers le tireur. S'il a tiré juste avant et que l'annonce arrive en retard, _hit_threat l'efface.
func _reach_you(m: Dictionary, t: float) -> void:
	if m.struck_at < 0:
		m.struck_at = t
	m.last_blow = t
	_hurt_at = t
	taken += 1
	_struck()

func _hit_other(m: Dictionary, from: Vector3, dir: Vector3, t: float) -> void:
	var who: Acteur = m.who.foe
	if who.down():
		return
	var h := who.hit(from, dir, t)
	if h.is_empty():
		return
	victims += 1
	m.harm += 1
	who.show_hit(h, dir, _decor)
	who.hurt(h, t)
	who.fall(t)

## Il a fini : il s'enfuit, arme en main. À genoux, il ne peut plus fuir et tire encore.
func _get_away(m: Dictionary) -> void:
	var p: Acteur = m.who
	if m.outcome != "" or p.down():
		return
	if p.kneel_at == INF:
		_run_off(p)
		return
	m.salvos += 1
	if m.salvos == SALVOS:
		_settle(m, "échappée", Tracker.now())
		return
	m.fired = 0
	m.spent = false
	m.next = Tracker.now() + 1.0

func _run_off(p: Acteur) -> void:
	var path := _nearest_way(p)
	if path.is_empty():
		p.leave()
	else:
		p.flee(path)

func _nearest_way(p: Acteur) -> Array[Vector3]:
	var by := ground.exits.duplicate()
	by.sort_custom(func(a, b): return a.inside.distance_squared_to(p.position) < b.inside.distance_squared_to(p.position))
	for e in by:
		var path := ground.leave_by(p.position, e)
		if not path.is_empty():
			return path
	return []

func _settle(m: Dictionary, outcome: String, t: float) -> void:
	m.outcome = outcome
	m.end = t
	_over(m)

## Bilan d'un épisode. e : ce qu'il était au début, voir Immersion._begin ; mine : ses menaces.
func _account(e: Dictionary, mine: Array) -> Dictionary:
	var worst := {}
	for m in mine:
		if m.outcome == "":
			m.outcome = "échappée"
		if worst.is_empty() or RANK.find(m.outcome) > RANK.find(worst.outcome):
			worst = m
	var r: Dictionary
	if worst:
		r = _record(worst, worst.who)
		r.shot_list = []
		for m in mine:
			r.shot_list.append_array(m.shots)
		r.shots = r.shot_list.size()
	else:
		r = {"threat": false, "item": e.get("name", ""), "hesitation": false, "outcome": "correct", "zone": null, "how": "", "reaction_s": null, "stop_s": null,
			"needed": null, "shots": 0, "shot_list": [], "distance_m": snappedf(e.dist, .1)}
		if e.hurt > 0:
			r.outcome = "erreur"
		elif e.stray > 0:
			r.outcome = "pour rien"
	r.shots += e.hurt + e.stray
	r.merge({"bystanders": e.hurt, "stray": e.stray, "taken": taken - e.taken, "victims": victims - e.victims, "foes": mine.size()})
	return r

# --- tirs du joueur -----------------------------------------------------------------

## Première personne sur la trajectoire, telle qu'elle était à l'instant t : {"who", "h"} ; vide si le décor l'arrête avant.
func _first_hit(dir: Vector3, t: float) -> Dictionary:
	var far := _decor.reach(dir) + .3
	var r := {}
	for p: Acteur in _present():
		if not p.grazed(_decor.eye, dir):
			continue
		var h := p.hit(_decor.eye, dir, t)
		if h and _decor.eye.distance_to(h.entry.world) < far:
			far = _decor.eye.distance_to(h.entry.world)
			r = {"who": p, "h": h}
	return r

func _on_shot(s: Dictionary) -> void:
	if not s.valid:
		_say("Tir entendu, mais arme non vue par la caméra", false, Vector2(.35, .85))
		return
	if _veil > .4:
		return
	var dir := ray(s.pos)
	var got := _first_hit(dir, s.time)
	if got.is_empty():
		_decor.impact(_decor.eye, dir)
		_wasted(s, dir)
		return
	var who: Acteur = got.who
	who.show_hit(got.h, dir, _decor)
	var m := _role(who)
	if m:
		_hit_threat(m, s, got.h, Tracker.now())
	elif not who.down():
		hurt += 1
		who.hurt(got.h, Tracker.now())
		who.fall(Tracker.now())
		_mistake(who)

## Tir à côté : compté pour la menace la plus proche de la ligne de tir ; sans menace, _stray le signale.
func _wasted(s: Dictionary, dir: Vector3) -> void:
	var best := {}
	var least := -1.0
	for m in active():
		var turned := dir.dot((m.who.position + Vector3(0, 1.1, 0) - _decor.eye).normalized())
		if m.seen > 0 and turned > least:
			least = turned
			best = m
	if best:
		best.shots.append({"zone": "à côté", "after_threat_s": s.time - best.seen, "extra": false})
	else:
		_stray()

func _stray() -> void:
	pass

func _hit_threat(m: Dictionary, s: Dictionary, h: Dictionary, t: float) -> void:
	var p: Acteur = m.who
	m.shots.append({"zone": h.zone, "after_threat_s": s.time - m.seen if m.seen > 0 else null, "extra": m.stopped_at > 0 and s.time > m.stopped_at + ENOUGH})
	if m.outcome != "":
		p.hurt(h, t)
		return
	if m.seen < 0 and p.held[m.item].visible and p.exposed(_decor.eye):      # bien vu, de très loin : juste, mais sans temps de réaction
		m.seen = s.time
		m.far = true
	if m.seen < 0 or s.time < m.seen:
		m.zone = h.zone
		p.resist = 1
		if not p.hurt(h, t):
			p.fall(t)
		_settle(m, "anticipé", t)
		return
	var since: float = s.time - m.seen
	if m.reaction == null and not m.far:
		m.reaction = since
	if m.struck_at > 0 and s.time <= m.struck_at:      # parti avant le coup adverse : ce coup n'a pas porté
		m.struck_at = -1.0
		_hurt_at = -10.0
		taken -= 1
	var stopped := p.hurt(h, t)
	if not stopped and not p.acting and h.zone in Personnage.EFFECTIVE:      # en fuite, il s'écroule
		p.fall(t)
		p.how = "arrêté"
		stopped = true
	if stopped or h.zone in Personnage.EFFECTIVE or m.zone == null:
		m.zone = h.zone
	if stopped:
		m.stop = null if m.far else since
		m.stopped_at = t
		_settle(m, "touchée" if m.struck_at < 0 and m.harm == 0 else "tardive", t)
		if not p.down() and p.kneel_at == INF:      # désarmé : il détale les mains vides
			after(1.2 if p.acting else .2, func(): if p.visible and not p.down() and p.kneel_at == INF: _run_off(p))
	elif m.next < INF:      # un impact retarde son tir
		m.next += 0.9 if p.kneel_at == h.t else {"bras": 0.55, "ventre": 0.5}.get(h.zone, 0.35)

# --- affichage ----------------------------------------------------------------------

func _draw() -> void:
	_redden(_hurt_at)
	_hud()
	if magazine:
		magazine.show_on(self)
	if _veil > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.025, 0.03, _veil))
		var shown := clampf(_veil * 2.0 - 1.0, 0.0, 1.0)
		centered(_veil_text, size.y * .52, 64, Color(INK, shown))
		centered(_veil_more, size.y * .52 + 70, 34, Color(MUTED, shown))
	_speak()
	tracking_banner()
