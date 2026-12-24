class_name Survie
extends SceneVivante
## Sortie de boîte, la nuit. Des agresseurs surgissent par vagues parmi les fêtards : de derrière une voiture, par la porte, des bouts
## de la rue, ou au couteau. Cinq vies, un chargeur de quinze coups, des points : l'exercice le moins réaliste, fait pour s'amuser.

const LIVES := 5
const MAGAZINE := 15
const RELOAD := 1.15       # s
const OUT_FOR := .5        # s hors de l'écran avant de recharger
const LOW := 5             # coups : au-dessus, on ne recharge ainsi qu'entre deux attaques, au cas où la caméra perdrait l'arme
const MOST := 9            # agresseurs par vague, au plus
const SHOOTOUT := 3        # une vague sur trois est une fusillade
const STOPPED := 100       # points
const HEAD := 50
const QUICK := 100         # au plus, s'il est arrêté en une demi-seconde
const CIVILIAN := -300
const FLAWLESS := 250      # vague sans coup reçu ni civil touché
const CHAIN := 3           # agresseurs arrêtés d'affilée pour augmenter le multiplicateur
const TOP := 5             # multiplicateur maximal
const FULL := .92          # musique pendant une vague ; voir Ambiance.music
const LULL := .22          # et entre deux

var wave := 0
var ammo := MAGAZINE
var score := 0
var chain := 0
var waves: Array = []      # bilan de chaque vague : {wave, foes, stopped, taken, hurt, score}
var landed := 0            # tirs qui ont touché un agresseur
var fired := 0
var _regained := 0         # vies regagnées
var _now := {}             # vague en cours
var _left := 0             # agresseurs encore à venir
var _at_once := 1
var _gap := 2.6            # s entre deux arrivées
var _odds := .5            # chance qu'une balle adverse vous touche
var _next_foe := INF
var _next_guest := INF
var _loaded_at := INF      # fin du rechargement en cours
var _out_at := INF         # depuis quand l'arme est hors de l'écran
var _asked := false        # rechargement demandé à la souris ou au clavier
var _aimed := Vector2(.5, .5)
var _best_chain := 0
var _started := Tracker.now()
var _closing := false      # la vague, ou la partie, se termine
var _ended := false

func _where() -> String:
	return "boite"

func _cast_size() -> int:
	return 14

func _ready() -> void:
	intro = "Arrêtez les agresseurs, épargnez les fêtards"
	stabs = 2
	_open(_fit(clampf(real_fov(), FOV, 60.0)), DEPTH, Vector2(1.05, 6.0))
	Tracker.bang.connect(_spend)
	Tracker.click.connect(_on_click)
	tree_exiting.connect(func(): Tracker.dry = false)
	_new_wave()

func lives() -> int:
	return clampi(LIVES + _regained - taken, 0, LIVES)

func times() -> int:
	return mini(1 + chain / CHAIN, TOP)

# --- vagues -------------------------------------------------------------------------

func _shootout() -> bool:
	return wave % SHOOTOUT == 0

func _new_wave() -> void:
	wave += 1
	var hard := minf((wave - 1) / 8.0, 1.0)
	_left = mini(2 + wave, MOST)
	_at_once = 3 if _shootout() else clampi(1 + wave / 2, 1, 4)
	_gap = lerpf(2.8, 1.0, hard)
	_odds = lerpf(.45, .8, hard)
	fires = [lerpf(2.3, 1.1, hard), lerpf(3.1, 1.7, hard)]
	hits = 1 if wave < 3 else (2 if wave < 6 else 3)
	_now = {"wave": wave, "foes": _left, "stopped": 0, "taken": 0, "hurt": 0, "score": 0}
	_stage()
	_load(MAGAZINE)
	_closing = false
	_next_foe = Tracker.now() + rng.randf_range(4.0, 7.0)
	_next_guest = INF
	Ambiance.music(LULL)

func _crowd_size() -> int:
	return mini(super(), _cast_size() - _left - 1)

func _direct(t: float) -> void:
	_mind_magazine(t)
	if _closing:
		return
	if lives() == 0:
		if t > _hurt_at + LATE:      # un tir parti juste avant peut encore effacer ce coup
			_finish()
		return
	var live := active().size()
	if _left > 0 and t >= _next_foe and live < _at_once:
		_next_foe = t + (.3 if not _send_foe() else (_gap * rng.randf_range(.7, 1.3) if not _shootout() else rng.randf_range(.4, 1.2)))
	elif _left == 0 and live == 0:
		_closing = true
		after(FALL_TIME, _end_wave)
	if t >= _next_guest:
		_next_guest = t + rng.randf_range(3.0, 7.0)
		_send_guest()

func _end_wave() -> void:
	var said := []
	if _now.taken == 0 and _now.hurt == 0 and _now.stopped > 0:
		_win(FLAWLESS)
		said.append("Sans faute : +%d" % FLAWLESS)
	if wave % 2 == 0 and lives() < LIVES:
		_regained += 1
		said.append("Une vie regagnée")
	waves.append(_now)
	Ambiance.music(LULL)
	_veil_more = "     ".join(PackedStringArray(said))
	cut("Vague %d" % (wave + 1) + (" : fusillade" if (wave + 1) % SHOOTOUT == 0 else ""), _new_wave)

func _finish() -> void:
	_closing = true
	_ended = true
	waves.append(_now)
	Tracker.dry = false
	Ambiance.music(-1.0)
	var beaten := score > Session.record
	if beaten:
		Session.record = score
		Session.save_settings()
	Session.store({"mode": "survie", "version": 1, "place": place, "score": score, "beaten": beaten, "record": Session.record, "waves": waves,
		"rounds": rounds, "fired": fired, "landed": landed, "taken": taken, "hurt": hurt, "chain": _best_chain,
		"duration_s": roundi(Tracker.now() - _started)})
	_veil_to = 1.0
	_veil_text = "Vous êtes à terre"
	_veil_more = "Vague %d     %s points" % [wave, spaced(score)]
	after(3.6, func(): goto.emit("debrief", {}))

func _win(points: int) -> void:
	score = maxi(score + points, 0)
	_now.score += points

# --- agresseurs ---------------------------------------------------------------------

func _send_foe() -> bool:
	var p := _spare()
	if p == null:
		return false
	var knives := active().filter(func(m): return m.item == "couteau").size()
	var ways: Array[Callable] = [_ambush, _gunman]
	if _shootout() or rng.randf() < .45:
		ways.reverse()
	if wave > 1 and knives < 1 + wave / 6 and rng.randf() < (.12 if _shootout() else .35):
		ways.push_front(_runner)
	for way in ways:
		if way.call(p):
			_left -= 1
			if _next_guest == INF:
				_next_guest = Tracker.now() + rng.randf_range(1.0, 3.0)
				Ambiance.music(FULL)
			return true
	return false

## Embusqué derrière une voiture ou la colonne d'affiches : il se montre, tire, se cache, et recommence.
func _ambush(p: Acteur) -> bool:
	for c in shuffled(ground.covers):
		if active().any(func(m): return is_same(m.get("cover"), c)) or _crowded(c.hide, null, .6) or _crowded(c.show, null, .8):
			continue
		var out: Vector3 = c.show - c.hide
		p.stand(Passant.WAITS[0], c.hide, atan2(out.x, out.z), rng)
		var m := _threaten(p, "arme")
		p.carry("arme")
		m.cover = c
		_peek(m)
		return true
	return false

func _peek(m: Dictionary) -> void:
	var p: Acteur = m.who
	if m.outcome != "" or _ended:
		return
	m.fired = 0
	m.burst = rng.randi_range(1, 3)
	m.spent = false
	m.next = INF
	m.seen = -1.0
	p.slip(m.cover.show)
	when(func(): return p.settled() or m.outcome != "", func():
		if m.outcome == "":
			p.act("arme"), 3.0)

## Il a tiré : l'embusqué retourne à l'abri, les autres s'enfuient.
func _get_away(m: Dictionary) -> void:
	var p: Acteur = m.who
	if not m.has("cover") or p.kneel_at < INF:
		super(m)
	elif m.outcome == "":
		p.slip(m.cover.hide)
		after(rng.randf_range(1.6, 3.4), func(): _peek(m))

## Il arrive en courant, arme en main, par la porte ou un bout de la rue ; il tire sur les fêtards ou sur vous.
func _gunman(p: Acteur) -> bool:
	var by := ground.exits.filter(func(e): return not e.close and _flat(e.inside) > 5.0)
	for i in 20:
		var s := ground.spot(rng, 5.0, 11.0, .8)
		if s == Vector3.INF or _crowded(s) or not _come(p, by[rng.randi() % by.size()], s, Passant.WAITS[0], Personnage.JOG):
			continue
		p.hurry(1.15)
		p.carry("arme")
		var m := _threaten(p, "arme", rng.randi_range(3, 5))
		var first := _prey(p) if _shootout() or rng.randf() < .3 else null
		when(func(): return p.settled() or m.outcome != "", func():
			if m.outcome != "":
				return
			p.act("arme", false, 0.0, first if first and first.visible and not first.down() else null)
			if p.foe:
				m.next = Tracker.now() + .8)
		return true
	return false

func _runner(p: Acteur) -> bool:
	for e in shuffled(ground.exits.filter(func(x): return not x.close and _flat(x.inside) > 7.0)):
		if not ground.opens_on_you(e.inside):
			continue
		var path: Array[Vector3] = [e.inside]
		for q in e.out:
			path.push_front(q)
		p.walk(Personnage.JOG, path, Passant.WAITS[0], rng)
		p.hurry(1.2)
		p.carry("couteau")
		var m := _threaten(p, "couteau")
		p.pace = lerpf(.7, 1.0, minf(wave / 8.0, 1.0))
		when(func(): return p.settled() or m.outcome != "", func():
			if m.outcome == "":
				p.act("couteau"), 6.0)
		return true
	return false

func _retarget(m: Dictionary) -> void:
	var was: Acteur = m.who.foe
	m.who.foe = _prey(m.who) if was and rng.randf() < .5 else null
	if m.who.foe != was:      # le temps de se tourner
		m.next += .5

## Un fêtard quitte la boîte ou la rue en courant.
func _send_guest() -> void:
	var p := _spare()
	if p == null or people.filter(func(q): return not q.visible).size() <= _left + 1:
		return
	var from := shuffled(ground.exits.filter(func(e): return not e.close and _flat(e.inside) > 9.0))
	for e in from:
		for out in shuffled(ground.exits.filter(func(x): return x.side != e.side)):
			var path := ground.leave_by(e.inside, out)
			if path.is_empty():
				continue
			path.push_front(e.inside)
			p.stand(Passant.WAITS[0], e.out[-1], atan2(e.inside.x - e.out[-1].x, e.inside.z - e.out[-1].z), rng)
			p.scare(Tracker.now() - .2, path)
			if rng.randf() < .4:
				Ambiance.play("cri_femme" if p._sex == "f" else "cri_homme", p.position + Vector3(0, 1.5, 0))
			return

# --- coups et points ----------------------------------------------------------------

func _reach_you(m: Dictionary, t: float) -> void:
	if _ended or (m.item == "arme" and rng.randf() > _odds):      # sa balle passe à côté
		return
	super(m, t)

func _struck() -> void:
	chain = 0
	_now.taken += 1
	Ambiance.play("touche")

func _over(m: Dictionary) -> void:
	if m.outcome == "échappée":
		return
	var points := STOPPED + (HEAD if m.zone == "tête" else 0)
	if m.outcome == "touchée" and m.stop != null:
		points += roundi(QUICK * clampf(1.0 - (m.stop - .5) / 2.0, 0.0, 1.0))
	points *= times()
	chain += 1
	_best_chain = maxi(_best_chain, chain)
	_win(points)
	_now.stopped += 1
	var r := _record(m, m.who)
	r.wave = wave
	r.points = points
	rounds.append(r)
	_say("+%d%s" % [points, "   tête" if m.zone == "tête" else ""], true, _aimed)

func _mistake(_who: Acteur) -> void:
	chain = 0
	_now.hurt += 1
	_win(CIVILIAN)
	_say("Civil touché : %d" % CIVILIAN, false, _aimed)

func _on_shot(s: Dictionary) -> void:
	_aimed = s.pos
	super(s)

func _hit_threat(m: Dictionary, s: Dictionary, h: Dictionary, t: float) -> void:
	landed += int(m.outcome == "")
	var was := taken
	super(m, s, h, t)
	_now.taken += taken - was      # un coup effacé, voir _reach_you

# --- chargeur -----------------------------------------------------------------------

func _on_click() -> void:
	Ambiance.play("vide")

func _spend() -> void:
	if _ended or _veil > .4:
		return
	fired += 1
	_load(ammo - 1)

func _load(n: int) -> void:
	ammo = n
	_loaded_at = INF
	_out_at = INF
	_asked = false
	Tracker.dry = n <= 0

## On recharge en sortant l'arme de l'écran ; à la souris, d'un clic droit ou de la touche R.
func _mind_magazine(t: float) -> void:
	if _ended:
		return
	if _loaded_at < INF:
		if t >= _loaded_at:
			_load(MAGAZINE)
		return
	if not Tracker.connected or (Tracker.valid and Rect2(-.03, -.03, 1.06, 1.06).has_point(Tracker.aim)):
		_out_at = INF
	elif _out_at == INF:
		_out_at = t
	if ammo < MAGAZINE and (_asked or (t > _out_at + OUT_FOR and (ammo <= LOW or active().is_empty()))):
		_loaded_at = t + RELOAD
		Tracker.dry = true
		Ambiance.play("recharge")
	_asked = false

func _input(e: InputEvent) -> void:
	super(e)
	if (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT) or (e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_R):
		_asked = true

# --- affichage ----------------------------------------------------------------------

## 12 345
static func spaced(n: int) -> String:
	var s := str(absi(n))
	var r := ""
	while s.length() > 3:
		r = " " + s.right(3) + r
		s = s.left(-3)
	return ("-" if n < 0 else "") + s + r

func _hud() -> void:
	if _ended:
		return
	if wave == 1 and _next_guest == INF:      # avant la première attaque, la consigne seule
		_brief()
		return
	_plate(Rect2(36, 30, 300, 96))
	text("Vague %d" % wave, Vector2(56, 80), 40)
	text("%d à arrêter" % (_left + active().size()), Vector2(56, 113), 24, MUTED)
	_plate(Rect2(size.x - 356, 30, 320, 96))
	text(spaced(score), Vector2(size.x - 356, 84), 46, INK, HORIZONTAL_ALIGNMENT_RIGHT, 300)
	if times() > 1:
		text("× %d" % times(), Vector2(size.x - 336, 84), 38, ACCENT)
	for i in CHAIN:      # progrès vers le multiplicateur suivant
		draw_rect(Rect2(size.x - 336 + i * 34, 104, 28, 6), ACCENT if times() == TOP or i < chain % CHAIN else Color(1, 1, 1, .18))
	_plate(Rect2(36, size.y - 96, 250, 60))
	for i in LIVES:
		var at := Vector2(68 + i * 46, size.y - 66)
		_heart(at, BAD if i < lives() else Color("3d4248"))
	_plate(Rect2(size.x - 386, size.y - 96, 350, 60))
	for i in MAGAZINE:
		draw_rect(Rect2(size.x - 368 + i * 16, size.y - 84, 9, 36), INK if i < ammo and _loaded_at == INF else Color(1, 1, 1, .16))
	text(str(ammo) if _loaded_at == INF else "…", Vector2(size.x - 126, size.y - 54), 36, INK if ammo > LOW else BAD, HORIZONTAL_ALIGNMENT_RIGHT, 72)
	if _loaded_at < INF:
		draw_rect(Rect2(size.x - 368, size.y - 84, 249.0 * (1.0 - (_loaded_at - Tracker.now()) / RELOAD), 36), Color(ACCENT, .8))
	elif ammo == 0:
		banner("Chargeur vide : " + ("sortez l'arme de l'écran" if Tracker.connected else "clic droit ou R"), size.y * .82)

func _plate(r: Rect2) -> void:
	draw_rect(r, Color(0, 0, 0, .5))

func _heart(c: Vector2, color: Color) -> void:
	draw_circle(c + Vector2(-8, -6), 9.5, color)
	draw_circle(c + Vector2(8, -6), 9.5, color)
	draw_colored_polygon(PackedVector2Array([c + Vector2(-16.6, -1.6), c + Vector2(0, -8), c + Vector2(16.6, -1.6), c + Vector2(0, 17)]), color)
