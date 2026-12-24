class_name Chrono
extends Stand3D
## Tir chronométré sur cible IPSC, au stand : une consigne, l'arme à l'étui, un bip, puis les tirs sont chronométrés et notés.
## La cible est vue à sa taille réelle pour la distance choisie, si elle tient dans l'écran. Après chaque passage, on la voit de près ;
## les trous sont ensuite bouchés. Avec la barricade, on part droit, à couvert derrière elle, et l'on tire par l'ouverture demandée.
## Déroulé, ordres et barème du règlement IPSC : le bip part 1 à 4 s après « Attention », un faux départ fait recommencer.

## parts : tirs demandés, partie du corps et nombre ; partie vide : au choix. reload : nombre de tirs après lequel recharger.
const ORDERS := {
	"tetes_torses": {"name": "2 tête, 2 torse", "parts": {"tête": 2, "torse": 2}},
	"cinq_torses": {"name": "5 torse", "parts": {"torse": 5}},
	"deux_tirs": {"name": "2 tirs", "parts": {"": 2}},
	"torses_tete": {"name": "2 torse, 1 tête", "parts": {"torse": 2, "tête": 1}},
	"rechargement": {"name": "2 torse, rechargez, 2 torse", "parts": {"torse": 4}, "reload": 2},
}
const RANGES := [5, 7, 10, 15, 25]      # m
const WORDS := {"chargez": "Chargez et tenez-vous prêt", "étui": "Arme à l'étui", "prêt": "Êtes-vous prêt ?", "attention": "Attention",
	"faux départ": "Faux départ : arme à l'étui"}
const STOWED := 1.0        # s, arme à l'étui avant de continuer
const SEEN := .12          # s à l'écran avant le bip : faux départ
const WAIT := Vector2(1, 4)     # s entre « Attention » et le bip
const SETTLE := 1.2        # s après le dernier tir demandé : un tir de plus compterait
const GIVE_UP := 6.0       # s sans tirer, le passage est terminé
const UNSEEN := 2.5        # s sans tirer, on prévient que la caméra ne voit pas l'arme
const TALLEST := .8        # part de la hauteur de l'écran que la cible peut prendre pendant les tirs
const LOOK := 9.0          # s devant la cible
const FILLS := .78         # part de la hauteur de l'écran que la cible occupe alors
const UPRIGHT := Vector2(.12, .16)      # m de côté, m vers le bas : au-delà, on n'est plus droit derrière la barricade
const LOWEST := .20        # m, de combien descendre au moins pour être accroupi
const LEFT := .27          # et où se trouve son milieu, dans la largeur

var phase := ""
var order := {}            # consigne en cours
var run := {}              # passage en cours ; go : instant du bip, last : dernier tir, up : l'arme est en ligne depuis le bip ou le rechargement
var target: Cible
var lean: Penche = Penche.new() if Session.obstacle else null
var wall: Barricade        # nul sans obstacle
var _low := .5             # m, de combien sa tête descend quand il est accroupi
var _known := false        # c'est mesuré
var _ports := []           # ouvertures qui restent à demander
var _off := -1.0           # depuis quand il n'est plus droit
var _since := 0.0          # début de la phase
var _lasts := 0.0
var _out := -1.0           # depuis quand l'arme est à l'écran, avant le bip
var _in := -1.0            # depuis quand elle est à l'étui
var _asked := false        # « arme à l'étui » déjà dit
var _drawn := ""           # dernière consigne tirée au hasard
var _aim := []             # vue du tireur : champ vertical, inclinaison, cap, en degrés
var _near := []            # devant la cible
var _view := []
var _from := []
var _to := []
var _moved := 1.0          # avancement du mouvement de la vue
var _takes := 1.0          # s
var _kept := [load(Cible.DIR + "trous.png"), load(Cible.DIR + "pastilles.png")]      # chargées avant le premier tir
var _lit := false

## Champ vertical, en degrés, pour une cible à « far » mètres : le vrai, ou juste assez large pour qu'elle tienne dans l'écran.
static func field(far: float) -> float:
	return maxf(real_fov(), rad_to_deg(2.0 * atan(Cible.SIZE.y / 2 * Cible.UNIT / TALLEST / far)))

func _where() -> String:
	return "stand"

func _fill(_back: float) -> void:
	pass

func _ready() -> void:
	count = Session.passes
	var far := float(Session.range_m)
	var middle := Cible.TOP - Cible.SIZE.y / 2 * Cible.UNIT
	_open(_fit(clampf(field(far), 5.0, 60.0)), far, Vector2(middle, far))
	target = Cible.new(far, (_decor as DecorPhoto).block(far))
	add_child(target)
	if lean:
		lean.stays = true
		tree_exiting.connect(lean.done)
		wall = Barricade.new(far)
		add_child(wall)
	_aim = [_cam.fov, rad_to_deg(_cam.rotation.x), 0.0]
	var close := rad_to_deg(2.0 * atan(Cible.SIZE.y / 2 * Cible.UNIT / FILLS / far))
	_near = [close, _aim[1], -rad_to_deg(atan((1.0 - 2.0 * LEFT) * tan(deg_to_rad(close / 2.0)) * _aspect()))]
	_view = [maxf(_aim[0], 46.0), -2.0, 0.0]      # d'abord la salle, puis la cible à sa taille réelle
	_look(_view, 1.0)
	_apply()
	if magazine:
		magazine.idle = true
		magazine.may = func(): return magazine.left == 0 or _must_reload()
		magazine.loaded.connect(func(): run.loads.append(run.shots.size()); run.up = false)
	_go("", 1.5)

## Vrai quand la consigne demande de recharger maintenant.
func _must_reload() -> bool:
	return magazine != null and order.has("reload") and run.shots.size() == order.reload and order.reload not in run.loads

# --- barricade ----------------------------------------------------------------------

## Où est la tête pour le jeu, à cet instant : m vers la droite, m vers le bas.
func _head(t := -1.0) -> Vector2:
	return Vector2(lean.x, Barricade.sunk(lean.drop, _low)) if t < 0.0 else Vector2(lean.at(t), Barricade.sunk(lean.low_at(t), _low))

func _follow(delta: float) -> void:
	# Il a pu lancer l'exercice, ou passer un résultat, tout près de l'écran : sa place se reprend jusqu'aux ordres.
	lean.follows = Penche.ALWAYS if phase in ["", "retour", "consigne", "chargez", "étui", "droit", "relevé"] else Penche.PLACE if phase == "bas" else Penche.NEVER
	lean.step(delta)
	wall.shift = _head()
	var away := phase == "cible" or (phase == "retour" and rounds.size() == count)
	wall.aside = move_toward(wall.aside, float(away), delta / .5)
	wall.place()
	if absf(lean.x) < UPRIGHT.x and lean.drop < UPRIGHT.y:
		_off = -1.0
	elif _off < 0:
		_off = Tracker.now()

func _upright() -> bool:
	return lean == null or (lean.ready and _off < 0 and (lean.still() or not lean.seen()) and not lean.near())

func _pick_port() -> String:
	if _ports.is_empty():
		_ports = shuffled(Barricade.PORTS.keys())
		if _ports[-1] == run.get("port"):
			_ports.push_front(_ports.pop_back())
	return _ports.pop_back()

# --- déroulement --------------------------------------------------------------------

func _go(to: String, lasts := 0.0) -> void:
	phase = to
	_since = Tracker.now()
	_lasts = lasts
	_out = -1.0
	_asked = false
	if magazine:
		magazine.idle = phase != "feu"

func _process(delta: float) -> void:
	queue_redraw()
	_light(delta)
	_move(delta)
	if wall:
		_follow(delta)
	var t := Tracker.now()
	if stowed():
		_out = -1.0
		_in = t if _in < 0 else _in
	else:
		_in = -1.0
		_out = t if _out < 0 else _out
	var done := t - _since >= _lasts
	match phase:
		"", "retour":
			if done:
				if wall and not _known and Tracker.connected:
					_go("droit")
				else:
					_next()
		"droit":
			if lean.ready and t - _since > 2.0:
				_go("bas" if lean.seen() else "relevé")
		"bas":
			if lean.moved():      # il n'était pas encore à sa place
				_go("droit")
			elif lean.crouched() > LOWEST and Tracker.valid:
				_low = lean.crouched()
				_go("relevé")
		"relevé":
			if _upright():
				_known = true
				lean.settled = true
				_next()
		"consigne":
			if done:
				if rounds.is_empty():
					_go("chargez", maxf(2.4, Sons.say("chargez") + .8))
				else:
					_go("étui")
		"chargez":
			if done:
				_go("étui")
		"étui":
			if _in > 0 and t - _in > STOWED and _upright():
				_go("prêt", maxf(1.5, Sons.say("pret") + .9))
			elif not _asked and t - _since > 2.5:
				_asked = true
				Sons.say("etui")
		"prêt":
			if _early(t):
				_go("étui")
			elif done:
				_go("attention", Sons.say("attention") + rng.randf_range(WAIT.x, WAIT.y))
		"attention":
			if _early(t):
				_false_start()
			elif done:
				_go("feu")
				run.go = Sons.beep()
		"feu":
			run.up = run.up or not stowed()
			var need: int = order.parts.values().reduce(func(a, b): return a + b)
			var last: float = maxf(run.go, run.last)
			var stuck := GIVE_UP * (2.0 if magazine and (magazine.busy() or magazine.left == 0) or run.shots.is_empty() else 1.0)
			if t > last + (SETTLE if run.shots.size() >= need else stuck):
				_judge()
		"cible":
			if done:
				_leave()
		"faux départ":
			if done:
				_go("étui")

func _early(t: float) -> bool:
	return (Tracker.connected and _out > 0 and t - _out > SEEN) or (wall != null and _off > 0 and t - _off > SEEN)

func _next() -> void:
	if rounds.size() == count:
		Session.store({"mode": "chrono", "version": 1, "place": place, "range_m": target.dist, "order": Session.order, "counted": magazine != null, "obstacle": wall != null, "passes": rounds})
		goto.emit("debrief", {})
		return
	var key := Session.order
	var keys := ORDERS.keys().filter(func(k): return magazine or not ORDERS[k].has("reload"))
	if key not in keys:
		keys.erase(_drawn)
		key = keys[rng.randi() % keys.size()]
	_drawn = key
	order = ORDERS[key].duplicate()
	if wall:
		order.port = _pick_port()
		wall.show_port(order.port)
	run = {"order": key, "port": order.get("port", ""), "shots": [], "loads": [], "go": INF, "last": 0.0, "up": false, "false_starts": 0}
	if magazine and (magazine.left == 0 or magazine.busy() or order.has("reload")):
		magazine.fill()
	_look(_aim, 1.6 if rounds.is_empty() else .7)
	_go("consigne", maxf(2.6, Sons.say(key) + .8))

func _false_start() -> void:
	run.false_starts += 1
	Sons.say("faux_depart")
	_go("faux départ", 2.6)

# --- tirs ---------------------------------------------------------------------------

func _on_shot(s: Dictionary) -> void:
	var on_screen: bool = s.valid and Rect2(0, 0, 1, 1).has_point(s.pos)
	if phase == "attention" or (phase == "feu" and s.time < run.go):
		if on_screen:
			_false_start()
		return
	if phase == "cible" and on_screen and s.time > _since + 1.0:
		_leave()
	if phase != "feu":
		return
	if not on_screen and (not run.up or _must_reload()):      # l'arme n'est pas en ligne : bruit de l'étui ou du chargeur
		if magazine:
			magazine.unfire()
		return
	run.up = true
	run.last = s.time
	var shot := {"t": s.time - run.go, "part": "", "zone": "?", "x": null, "y": null}
	run.shots.append(shot)
	if not s.valid:
		_say("Tir entendu, mais arme non vue par la caméra", false, Vector2(.35, .85))
		return
	var dir := ray(s.pos)
	if wall:
		var head := _head(s.time)
		shot.via = wall.crossing(_decor.eye, dir, head)
		if shot.via == "bois":
			shot.zone = ""
			wall.pierce(_decor.eye, dir, head, _decor)
			_say("Dans le panneau", false, s.pos)
			return
	var at := target.struck(_decor.eye, dir)
	shot.merge(Cible.judge(at), true)
	shot.x = roundi(at.x)
	shot.y = roundi(at.y)
	if Geometry2D.is_point_in_polygon(at, Cible.OUTLINE):
		target.pierce(at)
	else:
		_decor.impact(_decor.eye, dir)

func _judge() -> void:
	var r := Cible.mark(order, run.shots, run.loads)
	r.merge({"order": run.order, "port": run.port, "shots": run.shots, "loads": run.loads, "false_starts": run.false_starts, "first_s": null, "total_s": null, "factor": 0.0,
		"reload_s": null, "best": Session.bests.get(_key(), 0.0), "record": false})
	if run.shots:
		r.first_s = run.shots[0].t
		r.total_s = run.shots[-1].t
		r.factor = r.points / r.total_s
	for i in run.loads:
		if i > 0 and i < run.shots.size():
			r.reload_s = run.shots[i].t - run.shots[i - 1].t
	if r.faults.is_empty() and r.unseen == 0 and r.factor > r.best and not Session.laser_used:
		r.record = r.best > 0.0
		Session.bests[_key()] = r.factor
		Session.save_settings()
	rounds.append(r)
	_look(_near, .8)
	_go("cible", LOOK)

func _key() -> String:
	return record_key(run.order, target.dist, run.port)

static func record_key(what: String, far: float, port := "") -> String:
	return "%s %d" % [what, far] + (" " + port if port else "")

func _leave() -> void:
	target.patch()
	if lean:
		lean.rest()
	if rounds.size() < count:
		_look(_aim, .7)
	else:
		Sons.say("cessez")
	_go("retour", .8)

func _input(e: InputEvent) -> void:
	super(e)
	if e is InputEventKey and e.pressed and not e.echo and e.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
		if phase == "cible":
			_leave()
		elif phase in ["droit", "bas"]:      # la caméra ne le voit pas bien : on s'en passe
			_go("relevé")

# --- vue ----------------------------------------------------------------------------

func _look(to: Array, takes: float) -> void:
	_from = _view.duplicate()
	_to = to
	_moved = 0.0
	_takes = takes

func _move(delta: float) -> void:
	if _moved >= 1.0:
		return
	_moved = minf(_moved + delta / _takes, 1.0)
	for i in 3:
		_view[i] = lerpf(_from[i], _to[i], smoothstep(0.0, 1.0, _moved))
	_apply()

func _apply() -> void:
	_tan = tan(deg_to_rad(_view[0] / 2.0))
	_cam.fov = _view[0]
	_cam.rotation = Vector3(deg_to_rad(_view[1]), deg_to_rad(_view[2]), 0)

func _light(delta: float) -> void:
	super(delta)
	if _flash.visible or _lit:
		_lit = _flash.visible
		target.glow(_flash.position, _flash.light_energy / .12 if _lit else 0.0)
		if wall:
			wall.glow(_flash.position, _flash.light_energy / .12 if _lit else 0.0)

# --- affichage ----------------------------------------------------------------------

func _draw() -> void:
	if phase == "consigne":
		_show_order(size.y * .15)
	elif phase in ["droit", "bas", "relevé"]:
		_show_set_up()
	elif wall and phase in ["étui", "faux départ"] and not _upright():
		banner("Droit à votre place, arme à l'étui, sans bouger", size.y - 62)
	elif WORDS.has(phase):
		banner(WORDS[phase] + ("     " + order.name if phase in ["chargez", "étui", "prêt"] else ""), size.y - 62)      # en bas : la cible reste visible
	elif phase == "cible" and _moved >= 1.0:
		_results()
	if wall and phase in ["consigne", "chargez", "étui", "prêt", "attention", "feu", "faux départ"]:
		_plan()
	if phase != "cible":
		if wall:      # le bois est clair
			draw_rect(Rect2(36, 14, 330, 50), Color(0, 0, 0, .5))
		text("Passage %d / %d     %d m" % [mini(rounds.size() + 1, count), count, target.dist], Vector2(50, 50), 30, Color(1, 1, 1, .8))
		_speak()
		if magazine:
			magazine.show_on(self)
	if phase == "feu" and Tracker.now() > maxf(run.go, run.last) + UNSEEN and not (magazine and magazine.busy()):      # à l'étui, il est normal que l'arme ne soit pas vue
		tracking_banner()

func _show_order(y: float) -> void:
	draw_rect(Rect2(0, y - 96, size.x, 176), Color(0, 0, 0, .6))
	centered(order.name, y, 84)
	var how := "Arme à l'étui. Dégainez au bip"
	if wall:
		var p: Dictionary = Barricade.PORTS[order.port]
		how = "%s, %s. Restez droit jusqu'au bip" % [p.stance, p.name]
	centered(how, y + 54, 32, ACCENT)

## Avant le premier passage : la caméra apprend où sa tête descend quand il s'accroupit.
func _show_set_up() -> void:
	var y := size.y * .15
	match phase:
		"droit":
			banner("Reculez à votre place de tir et tenez-vous droit", y)
			if not lean.seen():
				draw_rect(Rect2(0, y + 28, size.x, 64), Color(0, 0, 0, .55))
				centered("La caméra cherche votre tête et vos épaules", y + 70, 28)
		"bas":
			draw_rect(Rect2(0, y + 28, size.x, 104), Color(0, 0, 0, .55))
			banner("Accroupissez-vous, arme pointée vers l'écran, et ne bougez plus", y)
			var why := "%d cm plus bas" % roundi(maxf(lean.drop, 0.0) * 100)
			if not lean.seen():
				why = "La caméra ne voit plus votre tête : reculez, ou inclinez-la vers le bas"
			elif not Tracker.valid and lean.drop > LOWEST:
				why = "La caméra ne voit pas l'arme : reculez, ou inclinez-la vers le bas"
			centered(why, y + 70, 28)
			centered("Entrée : passer cette mesure", y + 112, 24, MUTED)
		"relevé":
			banner("Relevez-vous, arme à l'étui", y)

## Le panneau, l'ouverture demandée et la ligne de visée, à gauche de l'écran.
func _plan() -> void:
	var k := 165.0
	var box := Rect2(40, size.y * .5 - Barricade.TALL * k / 2 - 20, Barricade.WIDE * k + 56, Barricade.TALL * k + 96)
	draw_rect(box, Color(0, 0, 0, .6))
	Barricade.draw_flat(self, box.position + Vector2(28, 24), k, order.port, wall.sight(target.position.y - Cible.SIZE.y / 2 * Cible.UNIT))
	text(Barricade.PORTS[order.port].stance, Vector2(box.position.x, box.end.y - 24), 30, ACCENT, HORIZONTAL_ALIGNMENT_CENTER, box.size.x)

## Où écrire le numéro de chaque impact : tout près, sans cacher un autre impact ni un autre numéro.
static func beside(holes: Array) -> Array:
	var r := []
	for h in holes:
		var at: Vector2
		for k in 32:
			at = h + Vector2.from_angle(PI / 4 * (k - 1)) * (32 + 22 * (k / 8))
			if holes.all(func(o): return at.distance_to(o) > 24.0) and r.all(func(o): return at.distance_to(o) > 30.0):
				break
		r.append(at)
	return r

## La cible à gauche, impacts numérotés ; à droite, le chronomètre, chaque tir et la note.
func _results() -> void:
	var r: Dictionary = rounds[-1]
	var seen := range(r.shots.size()).filter(func(i): return r.shots[i].x != null)
	var holes := seen.map(func(i): return to_px(seen_at(target.world(Vector2(r.shots[i].x, r.shots[i].y)))))
	var tags := beside(holes)
	for i in seen.size():
		var n := str(seen[i] + 1)
		var way: Vector2 = tags[i] - holes[i]
		if way.length() > 40.0:
			draw_line(holes[i] + way.normalized() * 8, tags[i] - way.normalized() * 15, Color(ACCENT, .7), 2.0, true)
		var p: Vector2 = tags[i] + Vector2(-8.5 * n.length(), 11)
		draw_string_outline(ThemeDB.fallback_font, p, n, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, 9, Color(0, 0, 0, .8))
		text(n, p, 30, ACCENT)
	var x := size.x * .54
	var w := size.x * .43
	draw_rect(Rect2(x, 60, w, size.y - 120), Color(.04, .05, .06, .88))
	x += 44
	w -= 88
	text(ORDERS[r.order].name, Vector2(x, 128), 46)
	if r.port:
		text(Barricade.PORTS[r.port].stance, Vector2(x, 128), 30, ACCENT, HORIZONTAL_ALIGNMENT_RIGHT, w)
	var said: String = "consigne respectée" if r.faults.is_empty() else ", ".join(PackedStringArray(r.faults))
	text(said[0].to_upper() + said.substr(1), Vector2(x, 172), 28, GOOD if r.faults.is_empty() else BAD)
	Afficheur.show_time(self, Rect2(x, 200, w, 190), r.total_s, r.shots.size())
	var y := 446.0
	for c in [["Tir", 0.0], ["Temps", .16], ["Écart", .40], ["Impact", .64]]:
		text(c[0], Vector2(x + c[1] * w, y), 24, MUTED)
	for i in r.shots.size():
		var s: Dictionary = r.shots[i]
		y += minf(48.0, 340.0 / r.shots.size())
		text(str(i + 1), Vector2(x, y), 30, ACCENT)
		text(num(s.t) + " s", Vector2(x + .16 * w, y), 30)
		if i > 0:
			text(num(s.t - r.shots[i - 1].t) + " s", Vector2(x + .40 * w, y), 30, MUTED)
		text(Cible.told(s), Vector2(x + .64 * w, y), 30, INK if s.zone in ["A", "C", "D"] else BAD)
	y = size.y - 196
	if r.reload_s != null:
		text("Rechargement compris, %s s entre deux tirs" % num(r.reload_s), Vector2(x, y - 58), 26, MUTED)
	text("%d points sur %d" % [r.points, r.most], Vector2(x, y), 36)
	text("Facteur " + num(r.factor), Vector2(x, y), 36, INK, HORIZONTAL_ALIGNMENT_RIGHT, w)
	var best := "Nouveau record : %s avant" % num(r.best) if r.record else ("Record : " + num(r.best) if r.best > 0.0 else "")
	text(best, Vector2(x, y + 44), 26, GOOD if r.record else MUTED, HORIZONTAL_ALIGNMENT_RIGHT, w)
	if r.false_starts > 0:
		text("%d faux départ%s" % [r.false_starts, "s" if r.false_starts > 1 else ""], Vector2(x, y + 44), 26, MUTED)
	text("%s dans %d s     Tirez, ou Entrée : tout de suite" % ["Suite" if rounds.size() < count else "Bilan", ceili(_since + _lasts - Tracker.now())],
		Vector2(x, y + 104), 24, MUTED)
