class_name Stand3D
extends ScreenBase
## Socle des exercices en 3D : lieu, caméra, personnages, tirs, impacts, enchaînement des manches.
## Les exercices redéfinissent _spawn, _advance, _resolve et _result.

const PEOPLE := ["male_adult_01", "male_adult_05", "male_adult_08", "male_adult_14", "male_adult_18",
	"female_adult_01", "female_adult_05", "female_adult_11"]
const LATE := 0.2          # s, un tir est connu avec un léger retard : on attend avant de conclure
const FADE := 0.14
const ENOUGH := 0.5        # s après la mise hors de combat, au-delà un tir est de trop
const MUFFLED := .12       # musique de la boîte de nuit, entendue de la rue : voir Ambiance.music

var rng := RandomNumberGenerator.new()
var count := 12
var intro := ""
var rounds: Array = []
var person: Personnage
var cur := {}              # manche en cours ; vide entre deux manches
var next_at := 0.0
var feedback := {"t": -10.0, "text": "", "ok": true, "pos": Vector2.ZERO}
var _cast := {}
var _order: Array = []
var _cam := Camera3D.new()
var place := _where()
var _decor := Decor.create(place)
var _tan := 0.3
var _checked := -10.0
var _flash := OmniLight3D.new()      # lueur du tir sur la scène
var _flash_at := -10.0
var _his := OmniLight3D.new()        # lueur du tir adverse
var _his_at := -10.0
var _torch := Torche.new()
var _crowd: Passants                 # nul si le lieu n'en a pas
var _beam := Vector2(.5, .5)         # point éclairé par la torche, à l'écran
var magazine: Chargeur               # nul si les cartouches ne sont pas comptées

## Lieu de l'exercice : celui que le joueur a choisi, sauf si l'exercice a le sien.
func _where() -> String:
	return Session.place

## Champ vertical adapté au lieu : assez large pour la photo, sans dépasser ses bords.
func _fit(fov: float) -> float:
	return clampf(maxf(fov, _decor.least_fov), 5.0, rad_to_deg(2.0 * atan(tan(deg_to_rad(_decor.most_width / 2.0)) / _aspect())))

## fov : champ vertical en degrés ; back : mur du fond ; focus : hauteur et distance du point au centre de l'image.
func _open(fov: float, back: float, focus: Vector2) -> void:
	rng.randomize()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--graine="):
			rng.seed = int(a.get_slice("=", 1))
	Sons.place = place
	Ambiance.start(place)
	if place == "boite":
		Ambiance.music(MUFFLED)
	_tan = tan(deg_to_rad(fov / 2.0))
	_decor.build(back, back * _tan * _aspect())
	add_child(_decor)
	_cam.fov = fov
	_cam.far = 200.0
	_cam.position = _decor.eye
	_cam.rotation.x = -atan((_decor.eye.y - focus.x) / focus.y)
	add_child(_cam)
	_cam.make_current()
	_fill(back)
	Nuage.warm(self, _decor.eye + _cam.basis * Vector3(0, 0, -2),
		[Decor.hole(.035, Color.BLACK), Accessoires.pistol(), Accessoires.phone(), Accessoires.knife()])
	next_at = Tracker.now() + 2.5
	if _counted():
		magazine = Chargeur.new()
		magazine.may = _may_reload
		add_child(magazine)
	_flash.light_color = Color("ffca8a")
	_flash.omni_range = 16.0
	_flash.position = _decor.eye + Vector3(0.12, -0.12, -0.7)
	_flash.visible = false
	add_child(_flash)
	_his.light_color = Color("ffd9a0")
	_his.omni_range = 11.0
	_his.visible = false
	add_child(_his)
	add_child(_torch)
	Tracker.bang.connect(func(): _flash_at = Tracker.now())
	Tracker.shot.connect(_on_shot)

## Charge les personnages.
func _fill(back: float) -> void:
	for id in PEOPLE:
		var p := Personnage.new()
		add_child(p)
		p.setup(id)
		p.visible = false
		p.process_mode = PROCESS_MODE_DISABLED
		_cast[id] = p
	if _decor.crowd:
		_crowd = Passants.new(_decor, _tan * _aspect(), rng.seed + 1)
		add_child(_crowd)
		_crowd.stage(back - 3.5)
		Tracker.bang.connect(_crowd.alarm)

## Vrai si les cartouches sont comptées, et s'il faut donc recharger.
func _counted() -> bool:
	return Session.reload

## Vrai si sortir l'arme de l'écran recharge : quand il en reste peu, ou que rien ne presse.
func _may_reload() -> bool:
	return magazine.left <= Chargeur.LOW or cur.is_empty()

## Arme rangée ou canon hors de l'écran. À la souris, rien à vérifier.
func stowed() -> bool:
	return not Tracker.connected or not Tracker.valid or not Rect2(0, 0, 1, 1).has_point(Tracker.aim)

## Champ vertical réel de l'écran vu par le tireur, en degrés.
static func real_fov() -> float:
	return rad_to_deg(2.0 * atan(Session.screen_h_cm() / 2.0 / Session.distance_cm))

func _aspect() -> float:
	var s := DisplayServer.window_get_size()
	return float(s.x) / maxf(s.y, 1.0)

func shuffled(a: Array) -> Array:
	var r := a.duplicate()
	for i in range(r.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var x = r[i]
		r[i] = r[j]
		r[j] = x
	return r

## Impacts au thorax nécessaires : inconnu du tireur, qui doit continuer tant que la menace est debout.
func _resistance() -> int:
	var x := rng.randf()
	return 1 if x < 0.4 else (2 if x < 0.8 else 3)

## Écart latéral au hasard parmi les endroits libres, à une distance donnée ; path : chemin à dégager vers le tireur.
func _spot(dist: float, spread: float, path := 0.0) -> float:
	var free := []
	for i in range(-16, 17):
		var x := spread * i / 16.0
		var ok := true
		for step in int(path / .6) + 1:
			var k := 1.0 - step * .6 / dist
			ok = ok and _decor.is_free(Vector3(x * k, 0, -dist * k))
		if ok:
			free.append(x)
	return free[rng.randi() % free.size()] if free else 0.0

func _enter(item: String, hesitates: bool, x: float, dist: float, t: float) -> void:
	if _order.is_empty():
		_order = shuffled(PEOPLE)
	person = _cast[_order.pop_back()]
	person.position = Vector3(x, 0, -dist)
	person.rotation.y = atan2(-x, dist)
	person.process_mode = PROCESS_MODE_INHERIT
	person.visible = true
	person.eye = _decor.eye
	person.begin(item, hesitates, rng)
	cur = _part(item, hesitates, dist, t)
	if cur.threat:
		person.resist = _resistance()

## Ce que fait une personne à juger, et ce qui lui arrive. Temps à l'horloge du jeu ; négatif : pas encore.
static func _part(item: String, hesitates: bool, dist: float, t: float) -> Dictionary:
	return {"item": item, "hesitates": hesitates, "threat": item in ["arme", "couteau"], "dist": dist, "start": t, "seen": -1.0,
		"struck_at": -1.0, "outcome": "", "end": INF, "stopped_at": -1.0, "shots": [], "zone": null, "reaction": null, "stop": null}

## Lueurs, ombres et torche, à chaque image.
func _light(delta: float) -> void:
	var t := Tracker.now()
	_glow(0, _flash, t - _flash_at)
	_glow(1, _his, t - _his_at)
	_decor.shade(_present())
	var beat := Ambiance.beat()
	if beat >= 0.0:
		_decor.pulse(pow(1.0 - beat, 2.0))
	_aim_torch(delta)

## L'éclair d'un tir baigne le lieu, puis meurt en un dixième de seconde : l'œil garde le souvenir du flash.
func _glow(place: int, lamp: OmniLight3D, age: float) -> void:
	var u := exp(-maxf(age - .02, 0.0) / .035) if age >= 0.0 and age < .16 else 0.0
	lamp.visible = u > 0.0
	lamp.light_energy = _decor.flare * .12 * u
	_decor.glow(place, lamp.position, _decor.flare * u * (1.0 if place == 0 else .7))

## « who » tire vers un point : flamme, fumée, recul et détonation.
func _fire(who: Personnage, toward: Vector3) -> void:
	_his_at = Tracker.now()
	_his.position = who.muzzle()
	Nuage.shot(self, _his.position, (toward - _his.position).normalized())
	who.recoil(_his_at)
	Sons.enemy_shot()

func _process(delta: float) -> void:
	super(delta)
	var t := Tracker.now()
	_light(delta)
	if cur.is_empty():
		if t >= next_at and rounds.size() < count:
			_spawn(t)
			if _crowd and not rounds.is_empty():      # l'écran n'est noir qu'entre deux manches
				_crowd.stage(cur.dist)
		return
	# Test exact mais coûteux : au plus toutes les 15 ms, et seulement pendant que l'arme sort.
	if cur.threat and cur.seen < 0 and t - _checked > 0.015:
		_checked = t
		if person.exposed(_decor.eye):
			cur.seen = t
	if cur.outcome == "":
		_advance(t)
		if _crowd and cur.item == "arme" and cur.struck_at == t:
			_crowd.alarm()
	if t > cur.end:
		_close()

func _present() -> Array:
	return _cast.values().filter(func(p): return p.visible) + (_crowd.present() if _crowd else [])

## La torche suit l'arme ; elle s'éteint quand l'arme n'est plus vue.
func _aim_torch(delta: float) -> void:
	if not _decor.night:
		return
	if Session.torch and Tracker.valid:
		_beam = _beam.lerp(Tracker.aim, 1.0 - exp(-delta / .025)) if _torch.lit else Tracker.aim
		_torch.aim(_decor.eye, ray(_beam))
	else:
		_torch.off()
	_decor.light_up(_torch)

func _input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_T and _decor.night:
		Session.torch = not Session.torch
		Session.save_settings()

func _conclude(outcome: String, t: float, hold: float) -> void:
	cur.outcome = outcome
	cur.end = t + hold

func _close() -> void:
	var hurt := _crowd.clear() if _crowd else 0
	if hurt > 0:
		cur.outcome = "erreur"
	var r := _record(cur, person)
	if _crowd:
		r.bystanders = hurt
	r.merge(_extra())
	rounds.append(r)
	person.visible = false
	person.process_mode = PROCESS_MODE_DISABLED
	cur = {}
	next_at = Tracker.now() + rng.randf_range(0.5, 1.2)
	if rounds.size() == count:
		Session.store(_result())
		get_tree().create_timer(1.0).timeout.connect(func(): goto.emit("debrief", {}))

## Ce que le bilan garde d'une manche ou d'un événement.
static func _record(c: Dictionary, who: Personnage) -> Dictionary:
	return {"threat": c.threat, "item": c.item, "hesitation": c.hesitates, "outcome": c.outcome, "zone": c.zone,
		"how": who.how if c.outcome == "touchée" else "",
		"reaction_s": c.reaction, "stop_s": c.stop, "needed": who.resist if c.threat else null, "shots": c.shots.size(),
		"shot_list": c.shots, "distance_m": snappedf(c.dist, .1)}

func _say(s: String, ok: bool, pos: Vector2) -> void:
	feedback = {"t": Tracker.now(), "text": s, "ok": ok, "pos": pos}

## Direction monde d'un point de l'écran (0..1), quelle que soit la forme de la fenêtre.
func ray(p: Vector2) -> Vector3:
	return (_cam.basis * Vector3((p.x * 2 - 1) * _tan * _aspect(), (1 - p.y * 2) * _tan, -1)).normalized()

## Endroit de l'écran (0..1) où l'on voit un point du monde.
func seen_at(world: Vector3) -> Vector2:
	var d := _cam.basis.inverse() * (world - _decor.eye)
	return Vector2(d.x / -d.z / (_tan * _aspect()), -d.y / -d.z / _tan) * .5 + Vector2(.5, .5)

func _on_shot(s: Dictionary) -> void:
	if not s.valid:
		_say("Tir entendu, mais arme non vue par la caméra", false, Vector2(.35, .85))
		return
	var dir := ray(s.pos)
	var live: bool = not cur.is_empty() and s.time >= cur.start
	var h := person.hit(_decor.eye, dir, s.time) if live else {}
	var stray: bool = _crowd != null and h.is_empty() and _crowd.take(dir, s.time)
	if not h.is_empty():
		person.show_hit(h, dir, _decor)
	elif stray:
		_say("Passant touché", false, s.pos)
	else:
		_decor.impact(_decor.eye, dir)
	if not live:
		return
	cur.shots.append({"zone": "passant" if stray else h.get("zone", "à côté"), "after_threat_s": s.time - cur.seen if cur.seen > 0 else null,
		"extra": cur.stopped_at > 0 and s.time > cur.stopped_at + ENOUGH})
	if stray:
		return
	if cur.outcome == "":
		_resolve(s, h, Tracker.now())
		return
	if cur.shots[-1].extra:
		_say("Menace déjà arrêtée", false, s.pos)
	if not h.is_empty():      # il réagit encore, l'issue ne change plus
		person.hurt(h, Tracker.now())

## Règles communes. Seuls les tirs partis avant le coup adverse comptent.
func _resolve(s: Dictionary, h: Dictionary, t: float) -> void:
	if h.is_empty():
		_say("À côté", false, s.pos)
		return
	if cur.struck_at > 0 and s.time > cur.struck_at:
		person.hurt(h, t)
		return
	if not cur.threat or cur.seen < 0 or s.time < cur.seen:
		_say("Non hostile !" if not cur.threat else "Tir avant que l'arme soit visible", false, s.pos)
		cur.zone = h.zone
		person.resist = 1
		if not person.hurt(h, t):
			person.give_up(t)
		_conclude("erreur" if not cur.threat else "anticipé", t, 2.4)
		return
	var after: float = s.time - cur.seen
	if cur.reaction == null:
		cur.reaction = after
	var stopped := person.hurt(h, t)
	var trunk: bool = h.zone in Personnage.EFFECTIVE
	if stopped or trunk or cur.zone == null:
		cur.zone = h.zone
	if stopped:
		cur.stop = after
		cur.stopped_at = t
		_say("%s   %s en %s s" % [h.zone.capitalize(), person.how, num(after)], true, s.pos)
		_conclude("touchée", t, 2.6)
	else:
		_say("%s : continuez" % h.zone.capitalize(), trunk, s.pos)
		_on_wound(h)

# --- à redéfinir --------------------------------------------------------------------

func _spawn(_t: float) -> void:
	pass

func _advance(_t: float) -> void:
	pass

func _on_wound(_h: Dictionary) -> void:
	pass

func _extra() -> Dictionary:
	return {}

func _result() -> Dictionary:
	return {}

func _hud() -> void:
	pass

# --- affichage ----------------------------------------------------------------------

func banner(s: String, y: float) -> void:
	draw_rect(Rect2(0, y - 62, size.x, 90), Color(0, 0, 0, .55))
	centered(s, y, 40)

## Voile rouge : le tireur vient d'être touché.
func _redden(since: float) -> void:
	var a := clampf(1.0 - (Tracker.now() - since) / 0.8, 0.0, 1.0)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.75, 0.05, 0.05, 0.4 * a))

## Dernier message, près de l'impact.
func _speak() -> void:
	if Tracker.now() - feedback.t > 1.6:
		return
	var p := to_px(feedback.pos) + Vector2(24, -24)
	var w := ThemeDB.fallback_font.get_string_size(feedback.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 38).x
	p = Vector2(clampf(p.x, 30, maxf(size.x - w - 30, 30)), clampf(p.y, 60, maxf(size.y - 60, 60)))
	draw_rect(Rect2(p + Vector2(-14, -40), Vector2(w + 28, 54)), Color(0, 0, 0, .55))
	text(feedback.text, p, 38, GOOD if feedback.ok else BAD)

## Consigne affichée avant le début.
func _brief() -> void:
	banner(intro, size.y * .12)
	centered("L : laser" + ("     T : lampe torche" if _decor.night else ""), size.y * .12 + 70, 28)

func _draw() -> void:
	var t := Tracker.now()
	var dark := 0.0
	if cur.is_empty():
		dark = 1.0 if not rounds.is_empty() else 0.0
	else:
		dark = maxf(1.0 - (t - cur.start) / FADE if not rounds.is_empty() else 0.0, 1.0 - (cur.end - t) / FADE)
	if dark > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.02, 0.025, 0.03, clampf(dark, 0.0, 1.0)))
	if not cur.is_empty() and cur.struck_at > 0 and cur.outcome != "touchée":
		_redden(cur.struck_at)
	_speak()
	text("%d / %d" % [mini(rounds.size() + int(not cur.is_empty()), count), count], Vector2(50, 70), 34, Color(1, 1, 1, .7))
	if rounds.is_empty() and cur.is_empty():
		_brief()
	_hud()
	if magazine:
		magazine.show_on(self)
	tracking_banner()
