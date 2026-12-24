class_name Abri
extends SceneVivante
## Derrière un pilier du sous-sol. La vue suit la tête : on se penche pour voir et tirer, on revient droit pour se protéger. Un adversaire
## embusqué plus loin sort, tire et se recache. La règle est la même pour les deux camps : si vous le voyez, il vous voit.

const COUNT := 8           # adversaires
const HALF := .3           # m, demi-largeur de l'abri
const FRONT := 1.0         # m, de vous à l'abri
const THICK := .45
## Piliers adverses : m de côté, m devant, m du bord caché à découvert. Assez près pour qu'un torse dépasse 1 cm sur un petit écran,
## et vus des deux côtés de l'abri sans se pencher de plus de 55 cm.
const POSTS := [[-1.65, 6.5, 1.1], [0.0, 8.5, .8], [1.65, 6.5, 1.1], [-1.35, 5.0, 1.0], [1.35, 5.0, 1.0]]
const POST := .9           # m, leur largeur
const CAUGHT := .3         # s à découvert avant qu'une balle puisse vous atteindre
const SALVO := 5           # sorties d'un adversaire, puis il renonce
const BACK_TIME := 1.6     # s d'écran noir au moins, le temps de revenir droit

var lean := Penche.new()
var round_ := 0
var out := false           # vous dépassez de l'abri
var _out_since := INF
var _now := {}             # adversaire en cours : exposed (s), trips, longest, own (tirs dans l'abri), taken, sides
var _foe := {}             # sa menace, voir _threaten
var _waiting := true       # on attend que vous soyez droit
var _black_at := -10.0
var _ended := false
var _aimed := Vector2(.5, .5)

func _where() -> String:
	return "sous_sol"

func _cast_size() -> int:
	return 5

func _crowd_size() -> int:
	return 0

func _ready() -> void:
	count = COUNT
	intro = "Tenez-vous droit, face à l'écran"
	fires = [1.3, 2.0]
	var room := _decor as SousSol
	room.columns.append(AABB(Vector3(-HALF, 0, -FRONT - THICK), Vector3(HALF * 2, 3.2, THICK)))
	for p in POSTS:
		room.columns.append(AABB(Vector3(p[0] - POST / 2, 0, -p[1] - .25), Vector3(POST, 3.2, .5)))
	_open(_fit(clampf(real_fov(), FOV, 60.0)), 16.0, Vector2(1.25, 9.0))
	_stage()
	tree_exiting.connect(lean.done)

func _process(delta: float) -> void:
	lean.step(delta)
	_look_from(lean.x)
	super(delta)

## Déplace l'œil du tireur, donc l'image, les tirs qui partent et ceux qui le visent.
func _look_from(x: float) -> void:
	_decor.eye.x = x
	_cam.position.x = x
	_flash.position.x = x + .12
	for p in people:
		p.you = _decor.eye

# --- déroulement --------------------------------------------------------------------

func _direct(t: float) -> void:
	if _ended:
		return
	if _waiting:
		if lean.ready and _veil == _veil_to and t > _black_at + BACK_TIME:
			_waiting = false
			_veil_to = 0.0
			after(rng.randf_range(1.0, 2.2) if round_ else 2.5, _send)
		return
	if _foe and _foe.outcome == "":
		_expose(t)

## Vous dépassez si l'adversaire, à découvert, vous verrait ; caché, on compte comme s'il l'était.
func _expose(t: float) -> void:
	var from: Vector3 = _foe.cover.show + Vector3(0, 1.5, 0)
	var was := out
	out = (_decor as SousSol).struck(_decor.eye, (from - _decor.eye).normalized()).get("far", INF) > FRONT + THICK * 2
	if out:
		if not was:
			_out_since = t
			_now.trips += 1
			_now.sides[int(_decor.eye.x > 0)] += 1
		_now.exposed += get_process_delta_time() if Tracker.simulated < 0.0 else 1.0 / 60
		_now.longest = maxf(_now.longest, t - _out_since)
	else:
		_out_since = INF

func _send() -> void:
	round_ += 1
	out = false
	_out_since = INF
	_now = {"exposed": 0.0, "trips": 0, "longest": 0.0, "own": 0, "taken": 0, "sides": [0, 0]}
	var i := rng.randi() % POSTS.size()
	while round_ > 1 and i == _foe.post:
		i = rng.randi() % POSTS.size()
	var p := _spare()
	var c := _cover(i)
	p.stand(Passant.WAITS[0], c.hide, atan2(c.show.x - c.hide.x, .01), rng)
	_foe = _threaten(p, "arme")
	p.carry("arme")
	_foe.merge({"cover": c, "post": i, "peeks": 0})
	_peek(_foe)

## De quel côté il sort : le côté de l'allée pour les piliers de côté, sinon vous le verriez sans vous pencher.
func _cover(i: int) -> Dictionary:
	var at := Vector3(POSTS[i][0], 0, -POSTS[i][1] - .85)
	var side := -signf(at.x) if at.x != 0.0 else (1.0 if rng.randf() < .5 else -1.0)
	return {"hide": at, "show": at + Vector3(side * POSTS[i][2], 0, 0)}

func _peek(m: Dictionary) -> void:
	var p: Acteur = m.who
	if m.outcome != "" or _ended or p.down():
		return
	m.peeks += 1
	m.cover = _cover(m.post)
	m.fired = 0
	m.burst = rng.randi_range(1, 3)
	m.spent = false
	m.next = INF
	m.seen = -1.0
	m.fires_in = rng.randf_range(fires[0], fires[1])
	p.slip(m.cover.show)
	when(func(): return p.settled() or m.outcome != "", func():
		if m.outcome == "":
			p.act("arme"), 3.0)

## Il a tiré : il retourne à l'abri, puis recommence ; il finit par renoncer.
func _get_away(m: Dictionary) -> void:
	var p: Acteur = m.who
	if m.outcome != "" or p.down() or p.kneel_at < INF:
		super(m)
		return
	p.slip(m.cover.hide)
	if m.peeks >= SALVO:
		after(1.5, func(): if m.outcome == "" and not p.down(): _settle(m, "échappée", Tracker.now()))
	else:
		after(rng.randf_range(1.6, 3.2), func(): _peek(m))

func _over(m: Dictionary) -> void:
	if m.outcome == "touchée" or m.outcome == "tardive":
		_say("Arrêté", true, _aimed)
	after(.8 if m.outcome == "échappée" else FALL_TIME, _next)

func _next() -> void:
	var r := _record(_foe, _foe.who)
	r.merge(_now)
	r.peeks = _foe.peeks
	rounds.append(r)
	if round_ == COUNT:
		_ended = true
		_veil_to = 1.0
		_veil_text = "Terminé"
		_veil_more = ""
		Session.store(_result())
		after(1.6, func(): goto.emit("debrief", {}))
		return
	_veil_to = 1.0
	_veil_text = "Adversaire %d sur %d" % [round_ + 1, COUNT]
	when(func(): return _veil >= 1.0, func():      # l'écran reste noir jusqu'à ce que vous soyez droit
		_stage()
		lean.rest()
		_waiting = true
		_black_at = Tracker.now(), 3.0)
	_veil_more = "Revenez droit derrière l'abri"

func _result() -> Dictionary:
	return {"mode": "abri", "place": place, "rounds": rounds, "laser": Session.laser, "followed": lean.seen()}

# --- balles -------------------------------------------------------------------------

func _reach_you(m: Dictionary, t: float) -> void:
	if out and t - _out_since > CAUGHT:
		super(m, t)
		_now.taken += 1
	elif not out:
		var side := signf(m.who.position.x - _decor.eye.x)
		_decor.puff(Vector3(HALF * side, rng.randf_range(1.3, 1.75), -FRONT), Color("b9b5ab"))

func _struck() -> void:
	Ambiance.play("touche")

## Le tir part d'où était votre tête à cet instant, pas d'où elle est quand on l'apprend.
func _on_shot(s: Dictionary) -> void:
	_aimed = s.pos
	var here := _decor.eye.x
	_decor.eye.x = lean.at(s.time)
	var was := taken
	if s.valid and _veil <= .4 and _decor.reach(ray(s.pos)) < FRONT + .5:
		_now.own = _now.get("own", 0) + 1
		_say("Dans votre abri : penchez-vous plus", false, s.pos)
		_decor.impact(_decor.eye, ray(s.pos))
	else:
		super(s)
	if taken < was:      # un coup effacé, voir _hit_threat
		_now.taken -= 1
	_decor.eye.x = here

# --- affichage ----------------------------------------------------------------------

func _hud() -> void:
	if _ended:
		return
	text("%d / %d" % [clampi(round_, 1, COUNT), COUNT], Vector2(50, 70), 34, Color(1, 1, 1, .7))
	if round_ == 0:
		if _waiting:
			banner(intro, size.y * .12)
			if Tracker.connected and not lean.seen():
				centered("La caméra cherche votre tête et vos épaules", size.y * .12 + 70, 28)
		else:
			banner("Penchez-vous à gauche ou à droite pour voir", size.y * .12)
			centered("Droit, vous êtes à couvert." + ("" if lean.seen() else " La tête n'est pas suivie : flèches gauche et droite."), size.y * .12 + 70, 28)
		return
	if out:
		var lit := .5 + .5 * clampf((Tracker.now() - _out_since) / CAUGHT, 0.0, 1.0)
		var w := 14.0
		draw_rect(Rect2(size.x - w if _decor.eye.x > 0 else 0.0, 0, w, size.y), Color(BAD, .75 * lit))
