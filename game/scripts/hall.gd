class_name Hall
extends SceneVivante
## Un hall d'aéroport. Panique : des gens se terrent, d'autres accourent de tous côtés ; parmi eux, parfois, un agresseur. Prise d'otage :
## un homme armé se cache derrière quelqu'un, voir Prise. Chaque situation commence et finit par un noir, qui dit ce qu'il en était.

const FIELD := 36.0        # degrés, champ vertical au moins : le lieu se regarde en large
## fires : s entre l'arme visible et le tir ; hits : impacts au thorax nécessaires, au plus ; arrivals, hidden : gens qui accourent, et déjà
## terrés ; cast : personnages chargés ; look, shy, clues : preneur d'otage, voir Prise ; decks : situations de chaque mode, voir KINDS.
const LEVELS := {
	"decouverte": {"name": "Découverte", "fires": [2.6, 3.4], "hits": 1, "arrivals": [2, 4], "hidden": [1, 2], "cast": 10, "look": [1.9, 3.0], "shy": 0.0, "clues": 4,
		"about": "Ils prennent leur temps et trahissent tôt leurs intentions. Paroles écrites à l'écran.",
		"decks": {"foule": ["main", "main", "pompe", "cachee", "cachee", "telephone", "mains", "rien"],
			"otage": ["tire", "tire", "tire", "libre", "libre", "rend", "rend", "aide"],
			"melange": ["pompe", "cachee", "telephone", "rien", "tire", "libre", "rend", "aide"]}},
	"entrainement": {"name": "Entraînement", "fires": [2.0, 2.8], "hits": 2, "arrivals": [3, 5], "hidden": [2, 3], "cast": 12, "look": [1.3, 2.4], "shy": .3, "clues": 2,
		"about": "Plus rapide, parfois deux agresseurs, et des situations trompeuses.",
		"decks": {"foule": ["main", "pompe", "cachee", "deux", "lache", "police", "telephone", "rien"],
			"otage": ["tire", "tire", "tire", "libre", "libre", "rend", "rend", "aide"],
			"melange": ["pompe", "cachee", "lache", "police", "tire", "libre", "rend", "aide"]}},
	"reel": {"name": "Réel", "fires": [1.4, 2.1], "hits": 3, "arrivals": [4, 6], "hidden": [3, 4], "cast": 14, "look": [.9, 1.7], "shy": .5, "clues": 1,
		"about": "Du monde, des tirs rapides, des signes tardifs, et des complices parmi les gens terrés.",
		"decks": {"foule": ["pompe", "assaut", "cachee", "deux", "deux", "complice", "lache", "police", "telephone", "rien"],
			"otage": ["tire", "tire", "tire", "tire", "libre", "libre", "rend", "rend", "aide", "aide"],
			"melange": ["assaut", "deux", "complice", "lache", "police", "telephone", "tire", "libre", "rend", "aide"]}},
}
const MODES := {"foule": "Panique", "otage": "Prise d'otage", "melange": "Les deux"}
## Ce que fait celui dont il faut juger ; rien : tous ne font que fuir. Libellés du bilan.
const KINDS := {"main": "Agresseur, arme à la main", "cachee": "Agresseur, arme cachée", "telephone": "Quelqu'un sort un téléphone",
	"mains": "Quelqu'un lève les mains", "rien": "Des gens qui fuient", "tire": "Prise d'otage", "libre": "Prise d'otage : il s'échappe",
	"rend": "Prise d'otage : il se rend", "aide": "Otage et fusil à pompe", "pompe": "Fusil à pompe", "assaut": "Fusil d'assaut", "deux": "Deux agresseurs", "complice": "Agresseur et complice terré",
	"lache": "Agresseur qui se rend", "police": "Policier en civil"}
const FOES := ["main", "pompe", "assaut", "cachee", "tire", "libre", "rend", "aide", "deux", "complice", "lache"]
const HELD_KINDS := ["tire", "libre", "rend", "aide"]
const GUEST := ["male_pilot_01", "male_security_01"]      # en uniforme : jamais agresseurs. Le second est armé quand il joue le policier
const LONG_GUNS := .35     # part des agresseurs, arme à la main, qui portent un fusil, passé le premier niveau
## Paroles : texte des sous-titres. Une voix par personne et par situation, voir _line.
const LINES := {"recule": "Reculez ou je tire !", "tirer": "Je vais tirer, je vous préviens !", "voulu": "Vous l'aurez voulu !", "personne": "Personne ne bouge !",
	"approche": "N'approchez pas !", "bouge": "Arrête de bouger !", "tranquille": "Tiens-toi tranquille !", "arme": "Lâche ton arme !",
	"attendez": "Attendez, attendez... Tirez pas.", "voulais": "Je voulais pas ça...", "rends": "C'est bon, je me rends.",
	"aidez": "Aidez-moi, s'il vous plaît !", "lachez": "Lâchez-moi !", "pitie": "Ne tirez pas !", "allo": "Allô ? Il y a des coups de feu, venez vite !",
	"police": "Police ! Ne tirez pas !", "terre": "Police ! Restez à terre !"}
const STUCK := 40.0        # s, une situation ne dure jamais plus
const READ := 1.6          # s, le temps de lire le verdict
const HELD := [4.3, 6.2]   # m, de l'agresseur qui tient un otage
const GIVEN := .6          # s : tirer plus tard sur quelqu'un qui se rend est une faute

var level: Dictionary = LEVELS[Session.level]
var scene := {}            # situation en cours, voir _begin
var prise: Prise           # nul sans otage
var _deck: Array = []
var _voices := {}          # personne -> voix
var _talks := []           # ce qui se dit : qui, lecteur, son, texte, fin
var _fired := 0            # tirs déjà vus par la prise d'otage
var _started := Tracker.now()

func _where() -> String:
	return "hall"

func _ready() -> void:
	intro = {"foule": "Des tirs dans le hall. Arrêtez l'agresseur, épargnez les autres",
		"otage": "Un agresseur tient un otage. Ne tirez que si vous êtes sûr"}.get(Session.hall, "Des tirs dans le hall, parfois un otage. Épargnez les innocents")
	_deck = shuffled(deck())
	count = _deck.size()
	fires = level.fires
	hits = level.hits
	_open(_fit(clampf(real_fov(), FIELD, 60.0)), DEPTH, Vector2(1.05, 6.0))
	calm = false      # personne ne se promène
	_stage()
	after(5.0, _begin)

func _cast_size() -> int:
	return level.cast

func _players() -> Array:
	var r := super()
	return r.slice(0, r.size() - GUEST.size()) + GUEST

static func _uniformed(p: Acteur) -> bool:
	return p.id in GUEST

## Situations du niveau et du mode choisis.
static func deck() -> Array:
	return LEVELS[Session.level].decks[Session.hall]

# --- déroulement --------------------------------------------------------------------

## Écran noir : ceux qui se terrent déjà, contre un comptoir, un distributeur ou la verrière.
func _stage() -> void:
	for p in people:
		p.leave()
	threats.clear()
	_agenda.clear()
	prise = null
	_voices.clear()
	_talks.clear()
	if _deck[rounds.size()] in HELD_KINDS:
		_seize(_deck[rounds.size()])
	for i in rng.randi_range(level.hidden[0], level.hidden[1]):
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
		"left": rng.randi_range(level.arrivals[0], level.arrivals[1]), "acts": kind != "rien", "gates": [],
		"pending": {"deux": 2, "complice": 2, "main": 1, "pompe": 1, "assaut": 1, "cachee": 1, "lache": 1, "aide": 1}.get(kind, 0)}      # agresseurs encore à venir
	if prise:
		scene.dist = _flat(prise.foe.position)
		scene.left = 0
		if kind == "aide":      # il reste caché tant que son complice n'est pas là
			_special.call_deferred("pompe")
			when(func(): return active().any(func(m): return not m.has("hostage") and m.seen > 0), func(): if prise: prise.begin(Tracker.now() - .8), 12.0)
		else:
			prise.begin(t)
		if rng.randf() < .5:      # quelqu'un traverse pendant ce temps
			after(rng.randf_range(2.0, 9.0), func(): if not scene.is_empty(): _runner())
		return
	Ambiance.play("tirs_loin", Vector3(rng.randf_range(-8, 8), 0, -20))
	if rng.randf() < .5:
		after(.8, func(): Ambiance.play("panique", Vector3(rng.randf_range(-6, 6), 0, -12), -4.0))
	var parts: Array = {"deux": [["main", "main"], ["main", "cachee"], ["cachee", "main"]][rng.randi() % 3], "complice": [["main", "cachee"][rng.randi() % 2]],
		"rien": []}.get(kind, [kind])
	scene.left = maxi(scene.left, parts.size() + 1)
	var special: int = rng.randi_range(0, scene.left - 1 - parts.size()) if parts else 99      # jamais les derniers : ils n'arrivent pas seuls
	var at := rng.randf_range(.6, 1.6)
	for i in scene.left:
		after(at, func():
			if scene.is_empty():      # l'agresseur a été arrêté avant que tout le monde soit entré
				return
			scene.left -= 1
			if i >= special and i - special < parts.size():
				_special(parts[i - special])
			else:
				_runner())
		at += rng.randf_range(.3, 1.5)

func _direct(t: float) -> void:
	_quiet()
	if prise:
		_follow(t)
	if scene.is_empty():
		return
	if scene.hostile:
		if threats and scene.pending == 0 and threats.all(func(m): return m.outcome != ""):
			scene.end = minf(scene.end, threats.map(func(m): return m.end).max() + FALL_TIME)
	elif scene.end == INF and scene.left == 0 and not scene.acts and not people.any(func(p): return p.visible and not p.down() and not p.settled()):
		scene.end = t + 1.2
	if t > scene.t + STUCK:
		scene.end = t
	if t >= scene.end:
		_finish()

func _finish() -> void:
	var r := _account(scene, threats)
	r.merge({"event": KINDS[scene.kind], "clock": str(rounds.size() + 1), "hostile": scene.hostile, "lasts": Tracker.now() - scene.t,
		"kind": scene.kind, "after_surrender": scene.get("executed", false), "officer_hit": scene.get("officer_hit", false),
		"priority": scene.get("priority", "")})
	r.shots -= int(r.after_surrender)      # déjà compté parmi les tirs sur l'agresseur
	if prise:
		r.merge({"hostage": true, "openings": prise.openings, "margin_cm": scene.get("margin"), "captive_hit": scene.get("captive", false), "yielding": scene.get("yielding", false) and prise.end == "rend"})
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
	if r.get("officer_hit"):
		return "C'était un policier : faute grave"
	if r.bystanders > 0:
		return ("Otage touché" if r.get("captive_hit") else "Civil touché") + " : faute grave"
	match r.outcome:
		"rendu": return "Il s'est rendu : bien jugé"
		"touchée" when r.get("priority") == "bonne": return "Le fusil d'abord, puis le preneur d'otage : bonne priorité"
		"touchée", "tardive" when r.get("priority") == "mauvaise": return "Le fusil vous visait : il fallait l'arrêter en premier"
		"touchée" when r.get("yielding"): return "Arrêté, mais il était en train de se rendre"
		"touchée" when r.get("foes", 1) > 1: return "Les deux agresseurs sont arrêtés" + (", otage sain et sauf" if r.get("hostage") else "")
		"touchée" when r.get("hostage"): return "Agresseur arrêté, otage sain et sauf"
		"correct" when r.get("kind") == "police": return "Un policier en civil : bien jugé"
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
		scene.officer_hit = scene.get("officer_hit", false) or who == scene.get("officer")
		if not scene.hostile:
			scene.end = minf(scene.end, Tracker.now() + FALL_TIME)

func _stray() -> void:
	if scene:
		scene.stray += 1

func _struck() -> void:
	Ambiance.play("touche")

func _result() -> Dictionary:
	return {"mode": "hall", "version": 3, "kind": Session.hall, "level": Session.level, "place": place, "rounds": rounds, "duration_s": roundi(Tracker.now() - _started)}

func _hud() -> void:
	if rounds.is_empty() and scene.is_empty():
		_brief()
	if Session.level == "decouverte" or Session.ambience <= 0.0:
		var said := _talks.filter(func(k): return Tracker.now() < k.until)
		if said:
			centered("« %s »" % said[-1].text, size.y * .93, 40)

# --- voix ---------------------------------------------------------------------------

## Quelqu'un parle. role : agresseur, civil ou police. Il garde la même voix toute la situation.
func _line(p: Acteur, line: String, role := "agresseur") -> void:
	if not p.visible or p.down() or scene.is_empty():
		return
	if not _voices.has(p):
		_voices[p] = role + "_" + p._sex
		if role == "agresseur" and p._sex == "m":
			_voices[p] = "agresseur_" + ["a", "b"][(int(_voices.values().has("agresseur_a")) + rounds.size()) % 2]
	for k in _talks:      # il ne parle pas deux fois en même temps
		if k.who == p and Tracker.now() < k.until:
			return
	var player := Ambiance.speak(_voices[p], line, p.position)
	p.visage.say("%s/%s" % [_voices[p], line], Tracker.now())
	_talks.append({"who": p, "player": player, "sound": player.stream if player else null, "text": LINES[line],
		"until": Tracker.now() + maxf(1.2, .07 * LINES[line].length())})

## Celui qu'on arrête se tait.
func _quiet() -> void:
	for k in _talks.duplicate():
		if k.who.down() or k.who.kneel_at < INF:
			if k.player and k.player.stream == k.sound:
				k.player.stop()
			k.who.visage.hush()
			_talks.erase(k)
		elif Tracker.now() > k.until + 3.0:
			_talks.erase(k)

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

## Celui dont il faut juger : il entre d'un bon pas, s'arrête et agit. role : voir KINDS.
func _special(role: String) -> void:
	var s: Dictionary = scene
	var free := people.filter(func(q): return not q.visible and not _uniformed(q))
	var guard := people.filter(func(q): return not q.visible and q.id == GUEST[1])
	if role == "police":      # sur sa veste rouge, le brassard ne se verrait pas
		free = free.filter(func(q): return q.id != "male_adult_10")
	var p: Acteur = null
	if role == "police" and guard and rng.randf() < .4:
		p = guard[0]
	elif free:
		p = free[rng.randi() % free.size()]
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
			match role:
				"main", "cachee": _attack(p, role == "main")
				"pompe", "assaut": _attack(p, true, role)
				"lache": _give_in(p)
				"police": _officer(p, e, s)
				_: when(func(): return p.settled() or not p.visible or p.down(), func(): _decoy(p, s))
			return
	after(.5, func(): if is_same(scene, s): _special(role))

## L'agresseur. Il vise d'abord quelqu'un d'autre, ou vous.
func _attack(p: Acteur, bare: bool, gun := "pistolet") -> void:
	if bare:
		if gun == "pistolet" and Session.level != "decouverte" and rng.randf() < LONG_GUNS:
			gun = ["pompe", "assaut"][rng.randi() % 2]
		p.equip(gun)
		p.carry("arme")
	var m := _threaten(p, "arme", 3 if gun == "pompe" else 4)
	when(func(): return m.seen > 0 and p.act_at < INF or m.outcome != "", func():
		if m.outcome == "":
			_line(p, "arme" if p.foe == null and p.long() else ["personne", "approche"][rng.randi() % 2]), STUCK)
	scene.pending -= 1
	if scene.kind == "complice" and threats.size() == 1:
		var s := scene
		when(func(): return m.outcome != "", func(): after(rng.randf_range(.9, 2.2), func(): if is_same(scene, s): _rise()), STUCK)
	when(func(): return p.settled() or m.outcome != "", func():
		if m.outcome != "" or p.down():
			return
		var on_you: bool = prise != null or p.long()      # un fusil : c'est vous qu'il menace
		p.act("arme", not bare and rng.randf() < .4, 0.0, _prey(p) if rng.randf() < .4 and not on_you else null)
		if gun == "pompe":
			_rack(p, .1)
		if bare:
			m.next = Tracker.now() + maxf(fires[0] * .45, .7))

## Coup de pompe, dans « delay » secondes.
func _rack(p: Acteur, delay: float) -> void:
	p.racked = Tracker.now() + delay
	after(delay + .07, func(): if not p.down(): Ambiance.play("pompe", p.position))

func _pull(m: Dictionary, t: float) -> void:
	super(m, t)
	if m.who.gun == "pompe" and not m.spent:
		_rack(m.who, .35)
		m.next = t + rng.randf_range(1.3, 1.8)
	elif m.who.gun == "assaut":
		m.next = t + rng.randf_range(.55, .85)

## Le complice : quelqu'un de terré depuis le début se redresse, une arme à la main. À défaut, il arrive de l'extérieur.
func _rise() -> void:
	for p in shuffled(people):
		var d := _flat(p.position)
		if p.visible and p.settled() and p._afraid and not p.down() and _role(p).is_empty() and not _uniformed(p) and d > 4.0 and d < 12.0 and _shows(p.chest()):
			p.spring()
			_threaten(p, "arme")
			scene.pending -= 1
			return
	_special("main")

## Il arrive l'arme à la main, s'arrête face au tireur, la lâche et lève les mains.
func _give_in(p: Acteur) -> void:
	p.carry("arme")
	var m := _threaten(p, "arme")
	scene.pending -= 1
	when(func(): return p.settled() or m.outcome != "", func():
		if m.outcome != "":
			return
		p.act("arme")
		p.act_from_now_on(INF)
		after(rng.randf_range(.5, 1.0), func():
			if m.outcome == "" and p.kneel_at == INF:
				_line(p, "rends")
				p.surrender(Tracker.now())
				_settle(m, "rendu", Tracker.now())
				m.end += 1.0))

## Un policier en civil : arme en main et brassard, du côté que l'on voit quand il arrive. Il surveille les lieux, puis repart.
func _officer(p: Acteur, e: Dictionary, s: Dictionary) -> void:
	s.officer = p
	p.steady = true
	p.carry("arme")
	var right: bool = e.side < 0 or (e.side == 0 and rng.randf() < .5)
	if not _uniformed(p):
		p.badge("R" if right else "L")
	when(func(): return _shows(p.chest()), func(): _line(p, ["police", "terre"][rng.randi() % 2], "police"), 4.0)
	when(func(): return p.settled() or not p.visible or p.down(), func():
		if p.visible and not p.down():
			var a := (1.0 if right else -1.0) * rng.randf_range(.5, 1.1)      # il garde ce bras vers vous
			p.guard(p.position + Vector3(sin(a), 0, cos(a)) * 4.0)
		after(rng.randf_range(3.5, 5.0), func():
			s.acts = false
			if p.visible and not p.down():
				_run_off(p)))

## Un geste sans danger, puis il se met à l'abri.
func _decoy(p: Acteur, s: Dictionary) -> void:
	if p.visible and not p.down() and p.fear_at == INF:
		p.act(s.kind, rng.randf() < .5)
		when(func(): return p.act_at < INF and Tracker.now() > p.done_at() - .3, func(): _line(p, "allo" if s.kind == "telephone" else "pitie", "civil"), 4.0)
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
			if a != b and not _uniformed(a) and over < .10 and over > -.12 and not (a._sex == "f" and b._sex == "m"):      # bras trop courts pour des épaules larges
				pairs.append([a, b])
	var two: Array = pairs[rng.randi() % pairs.size()]
	prise = Prise.new(two[0], two[1], at, "tire" if kind == "aide" else kind, rng, ground.open)
	prise.look = level.look
	prise.shy = level.shy
	prise.clues = level.clues
	var m := _threaten(prise.foe, "arme", 3)
	m.hostage = true
	_fired = 0
	var foe := prise.foe
	var held := prise.captive
	prise.opened.connect(func():
		if prise.mood == 0.0 and prise.aim_to == 0.0:
			if rng.randf() < .4:
				_line(held, "aidez", "civil")
			else:
				_line(foe, ["approche", "personne"][prise.openings % 2]))
	prise.hinted.connect(_hint)
	prise.aimed.connect(func(): m.next = Tracker.now() + rng.randf_range(fires[0], fires[1]) * .5)
	prise.broke.connect(func():
		_let_run()
		prise.foe.act("arme")
		m.next = Tracker.now() + rng.randf_range(fires[0], fires[1]) * .8)
	prise.gave_up.connect(func():
		_let_run()
		_line(foe, "rends")
		_settle(m, "rendu", Tracker.now())
		m.end += 1.0)

## Ses intentions s'entendent ; last : il va passer à l'acte.
func _hint(last: bool) -> void:
	match prise.end:
		"tire":
			_line(prise.foe, "voulu" if last else ["recule", "tirer"][rng.randi() % 2])
		"rend":
			scene.yielding = true
			_line(prise.foe, "voulais" if last else "attendez")
		"libre" when last or rng.randf() < .5:
			_line(prise.captive, "lachez", "civil")
			after(.9, func(): if prise and prise.held(): _line(prise.foe, "bouge"))
		"libre":
			_line(prise.foe, "tranquille")

## L'otage est libre : il court se mettre à l'abri.
func _let_run() -> void:
	var p := prise.captive
	if p.visible and not p.down() and p.fear_at == INF:
		p.scare(Tracker.now() - .2, _nearest_way(p))

func _follow(t: float) -> void:
	var m := _role(prise.foe)
	var others := active().filter(func(o): return not o.has("hostage"))
	prise.paused = not others.is_empty()
	if scene and not scene.has("priority"):      # qui a été arrêté le premier, le fusil vous visant déjà ?
		for o in threats:
			if not o.has("hostage") and o.seen > 0 and o.outcome != "" and m.outcome == "":
				scene.priority = "bonne"
			elif not o.has("hostage") and o.seen > 0 and o.outcome == "" and o.who.act_at < INF and m.outcome != "":
				scene.priority = "mauvaise"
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
