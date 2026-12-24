class_name Personnage
extends Node3D
## Un personnage : attitude capturée, geste calculé, objet en main, impact sur la silhouette exacte, réaction selon la zone touchée.
## Face vers +Z, pieds à l'origine.

const IDLES := ["idle_neutral_01", "idle_nervous_01", "idle_waiting_01", "idle_look_around_01"]
const RUN := "run_fast_01"
const JOG := "run_neutral_01"
const LIMP := "run_injured"
const BACK := "walk_slow_01"      # jouée à l'envers pour reculer
## m/s, vitesse d'origine des allures capturées
const RUN_SPEED := {RUN: {"m": 5.84, "f": 5.30}, JOG: {"m": 2.88, "f": 2.77}, LIMP: {"m": 3.45, "f": 2.66}, BACK: {"m": .84, "f": .86}}
const REACH := 0.42        # s, main à la ceinture
const CONTACT := 1.25      # m, distance à laquelle le couteau touche
const HISTORY := 0.4       # s de poses gardées : un tir est connu avec un léger retard
const EFFECTIVE := ["tête", "thorax", "ventre", "bassin"]
const COUNTS := {"tête": INF, "thorax": 1.0, "ventre": 0.5, "bassin": 0.5}      # part d'un impact efficace
const DOWN := 0.45         # s, temps pour tomber à genoux
const GUNS := ["pistolet", "pompe", "assaut"]      # les deux dernières se tiennent à deux mains, crosse à l'épaule
const RACK := .55          # s, durée d'un coup de pompe
const NEAR := 2.0          # m, il s'arrête ou tombe au plus près à cette distance du tireur

var id := ""               # son dossier dans assets/personnages
var skel: Skeleton3D
var gestes := Gestes.new()
var anim := AnimationPlayer.new()
var item := ""
var hesitates := false
var act_at := INF          # début du geste (horloge du jeu)
var fall_at := INF         # il tombe pour de bon
var kneel_at := INF        # il tombe à genoux
var quit_at := INF         # il renonce : désarmé, ou à genoux au couteau
var how := ""              # « arrêté » ou « désarmé », vide tant qu'il est une menace
var pause := 0.0
var drawn := false         # l'objet est déjà en main : il n'a plus qu'à le lever
var speed := 1.0
var pace := 1.0            # allure de la course, 1 = vitesse réelle
var hold := 0.0            # s, couteau montré avant de courir
var held := {}             # objet -> Node3D
var gun := "pistolet"      # ce qu'est son « arme », voir GUNS et equip
var racked := -INF         # dernier coup de pompe
var resist := 1            # impacts au thorax nécessaires pour l'arrêter
var taken := 0.0
var velocity := 0.0        # m/s vers le tireur
var eye := Vector3(0, 1.6, 0)      # œil du tireur, qu'il regarde
var goal := Vector3.ZERO           # point au sol vers lequel il court : le tireur, sauf s'il s'en prend à quelqu'un d'autre
var stance := Callable()   # posture imposée par quelqu'un d'autre, au lieu du geste ; voir Prise
var _loosed := {}          # posture qu'il vient de quitter, et quand : la suivante s'y enchaîne
var yields := false        # il se rend : mains en l'air
var pressed := 0           # quelqu'un est contre lui, devant (1) ou derrière (-1) : il tombera de l'autre côté
var _hurts: Array = []     # impacts encaissés, tels que rendus par hit(), avec leur instant « t »
var _legs := 0             # impacts aux jambes
var _loose := false        # touché au haut du bras armé, il lâchera son arme
var _way := ""             # façon de tomber
var _tip_at := INF         # début de la chute elle-même, après un éventuel appui à genoux
var _side := 1.0           # côté du dernier impact
var _hands_then := {}      # position des mains quand il a renoncé
var _rng := RandomNumberGenerator.new()
var _drop_at := INF        # l'objet quitte sa main
var _drop_from: Transform3D
var _drop_push := Vector3.INF
var _held_then := []       # instant et position de l'objet tenu à l'image précédente
var _k := 1.0              # taille par rapport au personnage de référence
var _mesh: MeshInstance3D
var _history: Array = []   # [t, poses globales des os, transform du personnage]
var _skin := {}
var _marks: Array = []     # traces : {rest, size, t}
var _stains := ShaderMaterial.new()
var _cloth: Array[ShaderMaterial] = []      # matières de la peau et des vêtements
var visage: Visage
var limbs: Array[PackedVector4Array] = [PackedVector4Array(), PackedVector4Array()]      # membres, en segments : début et rayon, fin
var _shoes := {}
static var key := Vector4.ZERO       # lumière principale du lieu : place, et taille pour le bord des ombres ; 0 : le moteur s'en charge
static var _around: Array = []      # tous les personnages présents
var _sex := "m"

## Commence à charger leurs images, toutes à la fois ; setup() les reprend.
static var _all_tints := {}
var tints := PackedVector4Array()      # couleur moyenne de chaque membre, dans l'ordre de PARTS, pour les reflets

static func fetch(ids: Array) -> void:
	for who in ids:
		var dir := "res://assets/personnages/%s/" % who
		for f in ResourceLoader.list_directory(dir):
			if f.get_extension() in ["jpg", "png"]:
				ResourceLoader.load_threaded_request(dir + f)

static func _get_image(path: String) -> Texture2D:
	if ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		return ResourceLoader.load_threaded_get(path)
	return load(path)

func setup(who: String, clips := IDLES + [RUN, JOG, LIMP, BACK]) -> void:
	id = who
	if _all_tints.is_empty():
		_all_tints = JSON.parse_string(FileAccess.get_file_as_string("res://assets/personnages/teintes.json"))
	for c in _all_tints.get(who, []):
		tints.append(Vector4(c[0], c[1], c[2], 0))
	tints.resize(PARTS.size())
	_sex = id[0]
	var dir := "res://assets/personnages/%s/" % id
	var model: Node3D = load(dir + "modele.scn").instantiate()
	add_child(model)
	skel = model.get_node("Skeleton3D")
	_mesh = skel.get_node("Corps")
	_stains.shader = load("res://scripts/traces.gdshader")
	for i in _mesh.mesh.get_surface_count():
		var m := _material(dir, _mesh.mesh.surface_get_material(i).resource_name)
		m.next_pass = _stains
		_mesh.set_surface_override_material(i, m)
	_k = skel.get_bone_global_rest(skel.find_bone("Bip01 Head")).origin.y / 1.587
	visage = Visage.new(skel, hash(id) + get_instance_id())
	var lib := AnimationLibrary.new()
	for n in clips:
		lib.add_animation(n, load("res://assets/animations/%s_%s.res" % [_sex, n]))
	model.add_child(anim)
	anim.add_animation_library("", lib)
	skel.motion_scale = skel.get_bone_global_rest(skel.find_bone("Bip01")).origin.y / (0.895 if _sex == "m" else 0.923)
	_prepare_skin()
	skel.add_child(gestes)
	gestes.after = _after_pose
	held = {"arme": Accessoires.pistol(), "telephone": Accessoires.phone(), "couteau": Accessoires.knife()}
	for o in held.values():
		o.visible = false
		add_child(o)

## Change l'arme qu'il porte.
func equip(kind: String) -> void:
	if kind == gun:
		return
	gun = kind
	held.arme.queue_free()
	held.arme = {"pistolet": Accessoires.pistol, "pompe": Accessoires.shotgun, "assaut": Accessoires.rifle}[kind].call()
	held.arme.visible = false
	add_child(held.arme)

## Vrai pour une arme tenue à deux mains.
func long() -> bool:
	return gun != "pistolet"

func _material(dir: String, kind: String) -> Material:
	if kind == "opacity":
		var m := StandardMaterial3D.new()
		m.albedo_texture = _get_image(dir + "opacity_color.png")
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = 0.35
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.roughness = 1.0
		m.metallic_specular = 0.0      # sinon les mèches scintillent à contre-jour
		return m
	var c := ShaderMaterial.new()
	c.shader = load("res://scripts/peau.gdshader")
	c.set_shader_parameter("fade", .12)
	c.set_shader_parameter("key", key)
	for k in {"colour": "color", "relief": "normal", "matter": "matter"}.keys():
		c.set_shader_parameter(k, _get_image(dir + kind + "_%s.jpg" % {"colour": "color", "relief": "normal", "matter": "matter"}[k]))
	_cloth.append(c)
	return c

func _enter_tree() -> void:
	_around.append(self)

func _exit_tree() -> void:
	_around.erase(self)

## Remet le personnage debout, au repos, pour une nouvelle manche.
func begin(what: String, hesitate: bool, rng: RandomNumberGenerator) -> void:
	item = what
	equip("pistolet")
	racked = -INF
	hesitates = hesitate
	act_at = INF
	stance = Callable()
	_loosed = {}
	yields = false
	pressed = 0
	_stains.set_shader_parameter("band", 0.0)
	fall_at = INF
	kneel_at = INF
	quit_at = INF
	how = ""
	pause = rng.randf_range(0.9, 2.0) if hesitate else 0.0
	drawn = false
	goal = Vector3.ZERO
	speed = rng.randf_range(0.85, 1.2)
	pace = 1.0
	hold = 0.0
	resist = 1
	taken = 0.0
	velocity = 0.0
	_hurts.clear()
	_legs = 0
	_loose = rng.randf() < 0.5
	_tip_at = INF
	_rng.seed = rng.randi()
	_drop_at = INF
	_drop_push = Vector3.INF
	gestes.body = null
	gestes.kneel = 0.0
	gestes.lean = 0.0
	gestes.bend = Vector3.ZERO
	gestes.nod = Vector3.ZERO
	gestes.jolt = Vector3.ZERO
	gestes.drop = 0.0
	gestes.look_w = 0.0
	gestes.hands = {"R": {}, "L": {}}
	for o in held.values():
		o.visible = false
	_marks.clear()
	_show_marks()
	_history.clear()
	anim.speed_scale = 1.0
	anim.play(IDLES[rng.randi() % IDLES.size()], 0.0)
	anim.seek(rng.randf_range(0.0, 3.0), true)

## Tombe d'après son dernier impact. way : façon imposée, voir FALLS ; au hasard sinon.
func fall(t: float, way := "") -> void:
	_go_down(_hurts[-1] if _hurts else {"zone": "thorax", "side": 1.0 if _rng.randf() < 0.5 else -1.0}, t, way)

func down() -> bool:
	return fall_at < INF

## Temps avant que l'objet, ou les mains, se montrent.
func _lead() -> float:
	return 0.0 if drawn else (0.0 if item == "mains" and not hesitates else REACH) + pause

## Instant où l'objet, ou les mains, sont en position ; tient compte de la vitesse propre à chacun.
func done_at() -> float:
	return act_at + (_lead() + 0.6) / speed

## Encaisse un impact rendu par hit(). Renvoie vrai si la menace est arrêtée ; « how » dit comment.
func hurt(h: Dictionary, t: float) -> bool:
	h.t = t
	_hurts.append(h)
	taken += COUNTS.get(h.zone, 0.0)
	_legs += int(h.zone == "jambe")
	if taken >= resist or (h.zone == "bassin" and item == "couteau"):
		_go_down(h, t)
	elif h.zone == "bassin" or (h.zone == "jambe" and _legs == 2):
		kneel_at = minf(kneel_at, t)
		if item == "couteau":
			give_up(t)
	elif h.get("armed", false) and (h.part == "main" or _loose) and quit_at == INF:
		how = "désarmé"
		give_up(t)
	if how == "" and (down() or quit_at < INF):
		how = "arrêté"
	return how != ""

## Passe un brassard de police au bras « s », droit ou gauche.
func badge(s: String) -> void:
	var from := skel.get_bone_global_rest(skel.find_bone("Bip01 %s UpperArm" % s)).origin
	var to := skel.get_bone_global_rest(skel.find_bone("Bip01 %s Forearm" % s)).origin
	var along := (to - from).normalized()
	var front := Vector3(-1 if s == "R" else 1, 0, 0)
	_stains.set_shader_parameter("band_word", load("res://assets/personnages/brassard.png"))
	_stains.set_shader_parameter("band_at", from.lerp(to, .52))
	_stains.set_shader_parameter("band_along", along)
	_stains.set_shader_parameter("band_front", (front - along * front.dot(along)).normalized())
	_stains.set_shader_parameter("band", .055)

## Quitte la posture imposée.
func loosen() -> void:
	if stance.is_valid():
		stance = Callable()
		_blend()

## La posture suivante s'enchaînera à celle-ci.
func _blend() -> void:
	_loosed = {"t": Tracker.now(), "hands": gestes.hands.duplicate(true), "bend": gestes.bend, "nod": gestes.nod, "drop": gestes.drop}

## Il se rend : il lâche son arme et lève les mains.
func surrender(t: float) -> void:
	loosen()
	how = "rendu"
	yields = true
	give_up(t)

## Il n'est plus une menace : il lâche ce qu'il tient, aussitôt s'il est touché au bras, sinon une fois la main baissée.
func give_up(t: float) -> void:
	if quit_at == INF:
		quit_at = t
		_hands_then = gestes.hands.duplicate(true)
		_drop_at = t + (0.06 if how == "désarmé" else 0.28)

## Chute définitive : la façon de tomber dépend de la zone, de l'élan et du hasard.
func _go_down(h: Dictionary, t: float, way := "") -> void:
	if down():
		return
	give_up(t)
	fall_at = t
	_tip_at = t
	_side = h.side
	var upright: bool = _ground_speed() < 1.5 and kneel_at == INF and gestes.at.Pelvis.origin.y > 0.75 * gestes.rest.Pelvis.origin.y
	var x := _rng.randf()
	if way != "":
		_way = way
	elif h.zone == "tête":
		_way = "net"
	elif not upright:
		_way = "avant" if x < 0.5 else "côté"
	elif h.zone == "thorax":
		_way = "arrière" if x < 0.45 else ("côté" if x < 0.75 else "avant")
	else:
		_way = "genoux" if x < 0.6 else "avant"
	if _way == "arrière" and h.get("back", false):
		_way = "avant"
	if pressed > 0 and _way in ["avant", "genoux"]:
		_way = "arrière"
	elif pressed < 0:
		_way = "avant"
	if upright and _way in ["genoux", "avant"]:      # les genoux touchent le sol d'abord
		kneel_at = t
		_tip_at = t + (_rng.randf_range(0.65, 1.0) if _way == "genoux" else 0.3)
	elif _drop_at > t:      # encore en main : il la garde au début de la chute
		_drop_at = maxf(_drop_at, t + 0.5)

## Image affichée environ 50 ms avant la dernière.
func _earlier() -> Array:
	var r: Array = _history[0]
	for h in _history:
		if _history[-1][0] - h[0] > 0.045:
			r = h
	return r

## m/s, d'après les dernières images : vaut pour l'agresseur comme pour un passant.
func _ground_speed() -> float:
	var old := _earlier()
	return (_history[-1][2].origin - old[2].origin).length() / maxf(_history[-1][0] - old[0], 0.001)

## Recul de sa propre arme.
func recoil(t: float) -> void:
	_hurts.append({"t": t, "zone": "recul", "side": 0.0, "back": true})

## Montée en 60 ms, retour en un tiers de seconde.
static func _shock(age: float) -> float:
	return _swell(age, 0.06, 0.0, 0.2)

## Montée, tenue, puis retour jusqu'à une part qui reste.
static func _swell(age: float, up: float, hold_: float, back: float, stays := 0.0) -> float:
	return smoothstep(0.0, up, age) * lerpf(stays, 1.0, exp(-maxf(age - up - hold_, 0.0) / back))

# --- geste ------------------------------------------------------------------------

## Clés de la main droite, puis de la gauche : [instant, position, doigts, pouce, coude, flexion, index].
func _keys() -> Array:
	var hip := [Vector3(-.20, 1.00, -.15), Vector3(.15, -.85, -.35), Vector3(-.2, -.3, 1), Vector3(-.62, 1.25, -.45), .35, .35]
	var out := [Vector3(-.27, 1.10, .10), Vector3(.05, -.35, 1), Vector3(.1, 1, .3), Vector3(-.55, 1.05, -.45), .95, .55]
	var r := []
	var l := []
	var t := 0.0
	if not drawn and (item != "mains" or hesitates):
		t = REACH
		r.append([t] + hip)
	if hesitates and not drawn:
		t += pause
		r.append([t] + hip)
	match item:
		"arme" when long():
			for hand in [[r, _slung("R"), _shouldered("R")], [l, _slung("L"), _shouldered("L")]]:
				hand[0].append([t + .10] + hand[1])
				hand[0].append([t + .55] + hand[2])
		"arme":
			r.append([t + .24] + out)
			r.append([t + .52, Vector3(-.03, 1.40, .39), Vector3(.05, .0, 1), Vector3(.05, 1, 0), Vector3(-.42, 1.05, .10), 1.0, .25])
			l.append([t + .22, Vector3(.10, 1.12, .22), Vector3(-.5, .1, 1), Vector3(0, 1, 0), Vector3(.45, 1.0, .0), .4, .4])
			l.append([t + .54, Vector3(.05, 1.365, .38), Vector3(-.42, .02, 1), Vector3(.1, 1, 0), Vector3(.42, 1.02, .10), .85, .85])
		"telephone":
			r.append([t + .24] + out)
			r.append([t + .62, Vector3(-.10, 1.27, .30), Vector3(.22, .85, .35), Vector3(-1, .2, .1), Vector3(-.36, 1.0, .05), .55, .45])
		"mains":
			r.append([t + .55, Vector3(-.36, 1.60, .20), Vector3(-.12, 1, .02), Vector3(1, .1, .1), Vector3(-.52, 1.15, .10), .12, .08])
			l.append([t + .60, Vector3(.36, 1.61, .20), Vector3(.12, 1, .02), Vector3(-1, .1, .1), Vector3(.52, 1.15, .10), .12, .08])
		"couteau":
			r.append([t + .24] + out)
			if hold >= 1.0:      # il le montre : levé près de l'épaule, lame à plat vers le tireur
				r.append([t + .60, Vector3(-.42, 1.44, .18), Vector3(.75, .10, .65), Vector3(-.10, 1, .05), Vector3(-.56, 1.10, -.05), 1.0, 1.0])
	return [r, l]

## Mains sur une arme longue, au repos des coudes : en travers du ventre, canon vers le sol à sa gauche.
func _slung(s: String) -> Array:
	if s == "R":
		return [Vector3(-.17, 1.09, .13), Vector3(.55, -.42, .72), Vector3(.25, .9, .34), Vector3(-.46, 1.12, -.20), 1.0, .2]
	return [Vector3(.055, .93, .33), Vector3(-.10, -.45, .88), Vector3(.75, .55, .35), Vector3(.36, 1.02, .0), .8, .8]

## Crosse à l'épaule, œil derrière le canon. Le canon passe un peu à côté du tireur : pile de face, il ne se verrait pas.
func _shouldered(s: String) -> Array:
	if s == "R":
		return [Vector3(-.105, 1.425, .20), Vector3(.17, .0, 1), Vector3(.05, 1, 0), Vector3(-.42, 1.16, .04), 1.0, .25]
	return [Vector3(.037, 1.395, .465), Vector3(-.45, .28, .85), Vector3(.75, .6, .2), Vector3(.24, 1.08, .26), .8, .8]

## Une main de l'arme longue, sans délai ; voir _pose.
func _grip(s: String, v: Array) -> Dictionary:
	return {"w": 1.0, "pos": v[0] * _k, "f": v[1].normalized(), "k": v[2].normalized(), "elbow": v[3] * _k, "curl": v[4], "index": v[5]}

## Passe par toutes les clés sans s'y arrêter, sauf là où deux clés identiques marquent une attente.
static func _through(keys: Array, i: int, c: int, u: float):
	var a: Array = keys[i]
	var b: Array = keys[i + 1]
	var h: float = b[0] - a[0]
	var ma = a[c] * 0.0
	var mb = a[c] * 0.0
	if i > 0 and keys[i - 1][c] != a[c]:
		ma = (b[c] - keys[i - 1][c]) / (b[0] - keys[i - 1][0]) * h
	if i + 2 < keys.size() and a[c] != b[c]:
		mb = (keys[i + 2][c] - a[c]) / (keys[i + 2][0] - a[0]) * h
	var u2 := u * u
	var u3 := u2 * u
	return a[c] * (2 * u3 - 3 * u2 + 1) + ma * (u3 - 2 * u2 + u) + b[c] * (3 * u2 - 2 * u3) + mb * (u3 - u2)

## « from » : instant où cette main commence à bouger.
func _pose(keys: Array, t: float, from := 0.0) -> Dictionary:
	if keys.is_empty() or t <= from:
		return {}
	var v: Array = keys[0].slice(1)
	for i in keys.size() - 1:
		if t > keys[i][0]:
			var u := clampf((t - keys[i][0]) / (keys[i + 1][0] - keys[i][0]), 0.0, 1.0)
			for c in v.size():
				v[c] = _through(keys, i, c + 1, u)
	return {"w": smoothstep(from, keys[0][0], t), "pos": v[0] * _k, "f": v[1].normalized(), "k": v[2].normalized(), "elbow": v[3] * _k,
		"curl": clampf(v[4], 0.0, 1.1), "index": clampf(v[5], 0.0, 1.1)}

## Le buste accompagne la main : l'épaule droite recule pour saisir, puis le corps se place derrière l'arme.
func _posture(t: float) -> void:
	var start := _lead()
	var grab := smoothstep(0.0, REACH, t) * (1.0 - smoothstep(start, start + 0.45, t)) if start > 0.0 else 0.0
	var set_ := smoothstep(start + 0.05, start + 0.6, t)
	gestes.bend = Vector3(0.05, -0.24, 0.07) * grab
	gestes.drop = 0.012 * grab
	match item:
		"arme" when long():      # de profil, épaule gauche en avant
			gestes.bend += Vector3(0.16, -0.42, 0) * set_
			gestes.nod = Vector3(0.02, 0.0, -0.12) * set_
			gestes.drop += 0.05 * set_
		"arme":
			gestes.bend += Vector3(0.17, 0.05, 0) * set_
			gestes.nod = Vector3(-0.08, 0, 0) * set_
			gestes.drop += 0.045 * set_
		"mains":
			gestes.bend += Vector3(-0.05, 0, 0) * set_
			gestes.drop += 0.02 * set_
		"telephone":
			gestes.bend += Vector3(0.04, 0, 0) * set_
	gestes.drop *= _k

func _process(delta: float) -> void:
	if skel == null or not visible:
		return
	var now := Tracker.now()
	if now >= _tip_at:
		_fall_step(delta)
		return
	var t := (now - act_at) * speed if act_at < INF else 0.0
	gestes.nod = Vector3.ZERO
	gestes.jolt = Vector3.ZERO
	gestes.bend = Vector3.ZERO
	gestes.lean = 0.0
	gestes.drop = 0.0
	if quit_at < INF:
		_quit_step(now - quit_at, delta)
	elif stance.is_valid():
		stance.call(self)
	elif t > 0.0:
		var keys := _keys()
		# La main gauche ne part qu'une fois l'objet saisi : avant, elle trahirait l'arme.
		var lead := _lead()
		gestes.hands = {"R": _pose(keys[0], t), "L": _pose(keys[1], t, lead)}
		_posture(t)
		if gun == "pompe":
			_work_pump(now)
		gestes.look_w = smoothstep(0.0, 0.3, t)
		gestes.look = to_local(eye)
		if hesitates and t < lead:       # regard fuyant pendant l'hésitation
			gestes.look = Vector3(2.2 * sin(t * 1.9), 1.3, 3)
		elif item == "telephone":        # il regarde son écran, plus le tireur
			gestes.look = gestes.look.lerp(Vector3(-.08, 1.25, .5) * _k, smoothstep(lead + 0.2, lead + 0.6, t))
		if held.has(item):
			held[item].visible = t >= lead
		if item == "couteau" and t > lead + hold * speed:
			_rush(t - lead - hold * speed, now, delta)
	if _loosed:
		_ease(smoothstep(0.0, 0.35, now - _loosed.t))
	if kneel_at < INF:
		var u := clampf((now - kneel_at) / DOWN, 0.0, 1.0)
		gestes.kneel = u * u * (3.0 - 2.0 * u)
		gestes.bend += Vector3(0.22, 0, 0) * gestes.kneel
	_react(now)

func _ease(u: float) -> void:
	for s in gestes.hands:
		gestes.hands[s] = _between(_loosed.hands[s], gestes.hands[s], u)
	gestes.bend = _loosed.bend.lerp(gestes.bend, u)
	gestes.nod = _loosed.nod.lerp(gestes.nod, u)
	gestes.drop = lerpf(_loosed.drop, gestes.drop, u)
	if u >= 1.0:
		_loosed = {}

## Course vers le tireur, couteau en main, levé sur les derniers mètres.
func _rush(t: float, now: float, delta: float) -> void:
	var clip := LIMP if _legs > 0 else (RUN if pace > 0.75 else JOG)
	var own: float = RUN_SPEED[clip][_sex]
	if anim.current_animation != clip:
		anim.play(clip, 0.22)
	var slow := 1.0
	for h in _hurts:       # chaque impact casse l'élan un instant
		slow -= (0.75 if h.zone == "jambe" else 0.45) * exp(-maxf(now - h.t, 0.0) / (0.5 if h.zone == "jambe" else 0.3))
	var top: float = RUN_SPEED[RUN][_sex] * clampf(speed, 0.9, 1.1) * pace
	if _legs > 0:          # il boite
		top *= RUN_SPEED[LIMP][_sex] / RUN_SPEED[RUN][_sex]
	var to := Vector3(goal.x - position.x, 0, goal.z - position.z)
	var dist := to.length()
	velocity = move_toward(velocity, top * clampf(slow, 0.2, 1.0), 13.0 * delta) if dist > CONTACT else 0.0
	var dir := to.normalized()
	position += dir * minf(velocity * delta, maxf(dist - CONTACT, 0.0))
	rotation.y = atan2(dir.x, dir.z)
	anim.speed_scale = clampf(velocity / own, 0.25, 1.4) if dist > CONTACT else 0.0
	gestes.bend = Vector3(0.16 * (1.0 - smoothstep(0.0, 0.9, t)), 0, 0)
	# Bras libre pendant la course, puis coup porté.
	var raised := smoothstep(4.2, 2.6, dist)
	var stab := smoothstep(2.1, CONTACT, dist)
	var arm: Dictionary = gestes.hands.R
	arm.w = maxf(1.0 - smoothstep(0.1, 0.4, t), raised)
	arm.grip = 1.0
	if raised > 0.0:
		arm.pos = Vector3(-.30, 1.62, .12).lerp(Vector3(-.06, 1.38, .52), stab) * _k
		arm.elbow = Vector3(-.62, 1.40, .05).lerp(Vector3(-.45, 1.15, .15), stab) * _k
		arm.f = Vector3(.05, .75, .65).slerp(Vector3(.1, -.15, 1).normalized(), stab)
		arm.k = Vector3(.1, .65, -.75).lerp(Vector3(.1, 1, .35), stab).normalized()
	elif _legs > 0:      # l'allure blessée tient les deux mains au ventre : l'arme s'en écarte
		arm.w = 0.85
		arm.pos = Vector3(-.36, 1.04, .12) * _k
		arm.elbow = Vector3(-.60, 1.22, -.30) * _k
		arm.f = Vector3(-.05, -.35, 1).normalized()
		arm.k = Vector3(.1, 1, .35).normalized()
	arm.curl = 1.0
	arm.index = 1.0

## Après un coup de couteau, il recule d'un pas pour frapper de nouveau.
func step_back() -> void:
	position -= Vector3(goal.x - position.x, 0, goal.z - position.z).normalized() * 0.03
	velocity = -3.0

## Il a renoncé : son élan s'éteint, puis il recule de quelques pas s'il tient debout. t : secondes depuis.
func _quit_step(t: float, delta: float) -> void:
	var stands := kneel_at == INF and _legs == 0
	var want := -0.65 if stands and t > 0.3 and t < 1.9 else 0.0
	var to := Vector3(goal.x - position.x, 0, goal.z - position.z)
	var dist := to.length()
	var brake := maxf(8.0, velocity * velocity / (2.0 * maxf(dist - NEAR, 0.1))) if velocity > 0.0 else 2.5
	velocity = move_toward(velocity, want, brake * delta)
	position += to.normalized() * velocity * delta
	var clip := anim.current_animation
	if velocity > 1.0:
		clip = clip if clip in RUN_SPEED else JOG
	elif stands and absf(velocity) > 0.05:
		clip = BACK
	else:
		clip = IDLES[0]
	if clip != anim.current_animation and anim.has_animation(clip):
		anim.play(clip, 0.3)
	anim.speed_scale = velocity / RUN_SPEED[clip][_sex] if clip in RUN_SPEED else 1.0
	gestes.look = to_local(eye)
	gestes.look_w = lerpf(gestes.look_w, 0.6 if gestes.look.z > 0.0 else 0.0, 1.0 - exp(-delta / 0.25))
	for s in gestes.hands:
		gestes.hands[s] = _between(_hands_then.get(s, {}), _raised(s) if yields and not down() else {}, smoothstep(0.05, 0.4, t) if not yields else smoothstep(0.3, 1.0, t))

func _raised(s: String) -> Dictionary:
	var x := -1.0 if s == "R" else 1.0
	return {"w": 1.0, "pos": Vector3(.36 * x, 1.62, .18) * _k, "f": Vector3(.12 * x, 1, .02).normalized(), "k": Vector3(-x, .1, .1).normalized(),
		"elbow": Vector3(.52 * x, 1.15, .10) * _k, "curl": .12, "index": .08}

## Passe d'une consigne de main à une autre ; une consigne vide laisse la main à l'attitude capturée.
static func _between(a: Dictionary, b: Dictionary, u: float) -> Dictionary:
	if u <= 0.0 or (not a.has("pos") and not b.has("pos")):
		return a
	var r := (b if b.has("pos") else a).duplicate()
	r.w = lerpf(a.get("w", 0.0), b.get("w", 0.0), u)
	r.erase("grip")
	if a.has("pos") and b.has("pos"):
		var v: float = u * b.w / maxf(r.w, 0.001)
		for c in ["pos", "f", "k", "elbow", "curl", "index"]:
			r[c] = lerp(a[c], b[c], v)
		r.f = r.f.normalized()
		r.k = r.k.normalized()
	return r

## Porte la main « s » sur une blessure, paume contre le corps ; u : de 0 à 1.
func _press(s: String, h: Dictionary, u: float, shift := Vector3.ZERO) -> void:
	if u < 0.01 or h.back:
		return
	var pose: Transform3D = _history[-1][1][h.bone]
	var n: Vector3 = pose.basis.orthonormalized() * h.normal
	n = (n + Vector3(0, 0, 0.4)).normalized()
	var x := -1.0 if s == "R" else 1.0
	var f := Vector3(-x, 0.3, 0.1)
	f = (f - n * f.dot(n)).normalized()
	var wrist: Vector3 = pose * h.local + n * 0.028 - f * 0.085 * _k + shift
	wrist -= gestes.at.Spine2.origin - gestes.rest.Spine2.origin      # les consignes suivent déjà le buste
	gestes.hands[s] = _between(gestes.hands[s], {"w": 1.0, "pos": wrist, "f": f, "k": f.cross(n) * x, "elbow": Vector3(x * .62, 1.02, -.12) * _k,
		"curl": 0.35, "index": 0.25}, u)

## Réaction à chaque impact : franche au début, puis ce qu'il en reste.
func _react(now: float) -> void:
	var alone := 0.0      # l'arme n'est plus tenue que d'une main
	for h in _hurts:
		var age: float = now - h.t
		var e := _shock(age)
		if h.zone == "recul":
			for s in gestes.hands:
				if gestes.hands[s].has("pos"):
					gestes.hands[s].pos += Vector3(0, .035, -.05) * e
					gestes.hands[s].f = (gestes.hands[s].f + Vector3(0, .22 * e, 0)).normalized()
			continue
		var x: float = h.side      # +1 si touché à sa gauche
		var away := 1.0 if h.back else -1.0      # sens du choc : vers l'avant s'il est touché de dos
		var free := quit_at < INF
		match h.zone:
			"thorax":      # épaules rejetées en arrière, puis il se recroqueville, main à la poitrine
				var c := _swell(age, 0.18, 0.35, 0.3)
				gestes.bend += Vector3(0.28, -0.36 * x, 0) * away * e + Vector3(0.22, 0, 0) * c
				gestes.jolt += Vector3(-0.30, 0.12 * x, 0) * away * e
				gestes.drop += 0.05 * c
				_lower(0.16 * e + 0.10 * c)
				_press("L", h, c)
				alone = maxf(alone, c)
			"ventre":      # plié en deux, main au ventre ; il ne se redresse pas complètement
				var c := _swell(age, 0.14, 0.5, 0.5, 0.45)
				gestes.bend += Vector3(0.66, 0.12 * x, 0) * c
				gestes.jolt += Vector3(0.30, 0, 0) * _swell(age, 0.10, 0.1, 0.3)
				gestes.drop += 0.10 * c
				_lower(0.28 * _swell(age, 0.14, 0.25, 0.3))
				_press("L", h, smoothstep(0.05, 0.25, age))
				alone = maxf(alone, smoothstep(0.1, 0.5, age))
				if free:
					_press("R", h, smoothstep(0.1, 0.35, age), Vector3(0, -0.07, 0.02))
			"bassin":
				var c := _swell(age, 0.12, 0.3, 0.5, 0.3)
				gestes.bend += Vector3(0.34, 0, -0.16 * x) * c
				gestes.jolt += Vector3(0.25, 0, 0) * _swell(age, 0.10, 0.1, 0.3)
				gestes.lean += -0.10 * x * c
				_lower(0.30 * _swell(age, 0.12, 0.3, 0.3))
				_press("L", h, smoothstep(0.1, 0.4, age))
				alone = maxf(alone, smoothstep(0.1, 0.5, age))
			"jambe":       # l'appui cède, il se rattrape sur l'autre jambe
				var c := _swell(age, 0.10, 0.10, 0.28, 0.12)
				gestes.drop += 0.19 * c
				gestes.lean += -0.16 * x * c
				gestes.bend += Vector3(0.34, 0, 0.10 * x) * c
				_lower(0.18 * c)
				if velocity > 0.5 and not gestes.at.is_empty():      # il boite : il s'affaisse quand cette jambe porte
					var feet := [gestes.at.LFoot.origin.y, gestes.at.RFoot.origin.y]
					var bears := smoothstep(0.0, 0.12 * _k, (feet[1] - feet[0]) * x)
					gestes.drop += 0.07 * bears
					gestes.bend += Vector3(0.05, 0, -0.10 * x) * bears
				if item == "couteau" and x > 0.0 and skel.get_bone_name(h.bone).contains("Thigh"):
					_press("L", h, smoothstep(0.1, 0.4, age))
			"bras":
				gestes.bend += Vector3(0.06, -0.48 * x, 0) * away * e
				gestes.jolt += Vector3(-0.15, -0.2 * x, 0) * away * e
				if free and h.get("armed", false):      # penché sur son bras, il regarde sa main, puis le tireur
					var c := _swell(age, 0.45, 1.2, 0.6, 0.6)
					gestes.bend += Vector3(0.30, 0.12, -0.08) * c
					gestes.drop += 0.05 * c
					gestes.look = gestes.look.lerp(Vector3(-.1, 1.0, .5) * _k, _swell(age, 0.3, 0.7, 0.3))
				var own := "L" if x > 0.0 else "R"
				_fling(own, _swell(age, 0.07, 0.06, 0.2))
				if own == "L":
					gestes.hands.L = _between(gestes.hands.L, {}, smoothstep(0.1, 0.35, age))
					alone = maxf(alone, smoothstep(0.1, 0.5, age))
				elif free:       # bras blessé ramené contre lui, l'autre main dessus
					gestes.hands.R = _between(gestes.hands.R, {"w": 1.0, "pos": Vector3(-.06, 1.10, .24) * _k, "f": Vector3(.8, .1, .55).normalized(),
						"k": Vector3(-.3, .9, .3).normalized(), "elbow": Vector3(-.5, 1.02, -.05) * _k, "curl": 0.5, "index": 0.45}, smoothstep(0.15, 0.55, age))
					gestes.hands.L = _between(gestes.hands.L, {"w": 1.0, "pos": Vector3(.09, 1.12, .27) * _k, "f": Vector3(-1, .1, .15).normalized(),
						"k": Vector3(.1, 1, .1).normalized(), "elbow": Vector3(.52, 1.0, -.05) * _k, "curl": 0.4, "index": 0.35}, smoothstep(0.0, 0.25, age))
					_press("L", h, smoothstep(0.3, 0.6, age))
	if item == "arme" and quit_at == INF and gestes.hands.R.has("pos"):
		gestes.hands.R.pos += Vector3(-.09, .02, .12) * _k * alone
		gestes.hands.R.elbow += Vector3(.02, .13, .05) * _k * alone
		gestes.bend.y += 0.22 * alone

## Fait descendre les mains qui visent ou tendent quelque chose.
func _lower(by: float) -> void:
	for s in gestes.hands:
		if gestes.hands[s].has("pos"):
			gestes.hands[s].pos += Vector3(0, -by, -0.4 * by)

## Bras rejeté en arrière.
func _fling(s: String, u: float) -> void:
	if u < 0.01 or gestes.at.is_empty():
		return
	var x := -1.0 if s == "R" else 1.0
	var hand: Transform3D = gestes.at[s + "Hand"]
	var ax := gestes.hand_axes(s, hand.basis)
	var arm: Dictionary = gestes.hands[s]
	if not arm.has("pos") or arm.w < 0.05:
		arm = {"w": 0.0, "f": ax.x, "k": ax.y, "curl": 0.4, "index": 0.4}
	arm = arm.duplicate()
	gestes.hands[s] = _between(arm if arm.has("pos") else {}, {"w": 1.0, "pos": Vector3(x * .42, 1.02, -.30) * _k, "f": Vector3(x * .3, -.75, -.5).normalized(),
		"k": Vector3(-x * .3, -.4, .8).normalized(), "elbow": Vector3(x * .55, 1.15, -.45) * _k, "curl": 0.4, "index": 0.3}, u)

## Vitesses ajoutées au départ de la chute, en m/s : tronc vers l'avant, vers le côté touché, bassin vers l'avant, genoux vers l'avant ;
## puis tenue des muscles et temps qu'ils mettent à lâcher.
const FALLS := {"net": [-0.6, 0.45, -0.2, 1.0, 0.0, 0.1], "arrière": [-1.1, 0.15, -0.5, 0.5, 0.25, 0.2], "avant": [1.7, 0.1, 1.2, 0.0, 0.5, 0.35],
	"côté": [-0.1, 1.0, 0.0, 0.7, 0.25, 0.2], "genoux": [-0.2, 1.9, -0.6, 0.0, 0.15, 0.3]}

func _fall_step(delta: float) -> void:
	if gestes.body == null:
		gestes.body = _body()
	gestes.body.advance(delta)
	anim.speed_scale = 0.0
	for s in gestes.hands:      # les doigts se desserrent
		var c: Dictionary = gestes.hands[s]
		if c.has("curl"):
			c.grip = maxf(c.get("grip", 0.0), c.w) * (1.0 if s == "R" and Tracker.now() < _drop_at else exp(-delta / 0.12))
			c.w = 0.0

## Corps qui part de la posture affichée, avec son élan et une poussée selon la façon de tomber.
func _body() -> Chute:
	var last: Array = _history[-1]
	var old := _earlier()
	var b := Chute.new(gestes.rest, _k, _skin.trunk, scale.x)
	var f: Array = FALLS[_way]
	b.tone = f[4]
	b.fade = f[5]
	b.near = NEAR
	b.bent = int(_side < 0.0)
	b.start(gestes.named(last[1]), last[2], gestes.named(old[1]), old[2], maxf(last[0] - old[0], 0.001))
	var turn := global_basis.orthonormalized()
	var ahead := 0.3 if _ground_speed() > 1.5 else 1.0      # en course, l'élan suffit
	b.push([Chute.SL, Chute.SR, Chute.N, Chute.CF, Chute.CB, Chute.H, Chute.W], turn * Vector3(_side * f[1], 0, f[0] * ahead))
	b.push([Chute.HL, Chute.HR, Chute.PF, Chute.PB], turn * Vector3(_side * f[1] * 0.6, 0, f[2] * ahead))
	b.push([Chute.KL, Chute.KR], turn * Vector3(0, 0, f[3]))
	var h: Dictionary = _hurts[-1] if _hurts else {"back": true}
	if not h.back and h.zone in ["thorax", "ventre"] and _way != "net":
		b.clutch(h.rest, h.zone == "ventre")
	return b

## Appelé une fois la pose finale connue : objet en main, marques d'impact, historique.
func _after_pose() -> void:
	var now := Tracker.now()
	var poses: Array[Transform3D] = []
	poses.resize(skel.get_bone_count())
	for i in poses.size():
		poses[i] = skel.get_bone_global_pose(i)
	_history.append([now, poses, skel.global_transform])
	_express(now)
	_shadow()
	while _history.size() > 2 and now - _history[0][0] > HISTORY:
		_history.pop_front()
	if held.has(item) and held[item].visible:
		var o: Node3D = held[item]
		if now >= _drop_at:      # l'objet lâché tombe au sol et y reste
			if _drop_push == Vector3.INF:
				_drop_from = o.global_transform.orthonormalized()
				_drop_push = ((_drop_from.origin - _held_then[1]) / maxf(now - _held_then[0], 0.001)).limit_length(3.0) if _held_then else Vector3.ZERO
			var g := now - _drop_at
			var high := maxf(_drop_from.origin.y - 0.02, 0.0)
			var land := (_drop_push.y + sqrt(_drop_push.y * _drop_push.y + 19.6 * high)) / 9.8
			var y := high + _drop_push.y * g - 4.9 * g * g if g < land else 0.9 * (g - land) - 4.9 * (g - land) * (g - land)      # un petit rebond
			var flat := Quaternion(Vector3.UP, 0.7) * Quaternion(Vector3.BACK, PI / 2)
			o.top_level = true
			var slid := _drop_push * minf(g, land + 0.18)
			o.global_transform = Transform3D(Basis(Quaternion(_drop_from.basis).slerp(flat, minf(g / land, 1.0))),
				Vector3(_drop_from.origin.x + slid.x, 0.02 + maxf(y, 0.0), _drop_from.origin.z + slid.z))
		else:
			var h: Transform3D = poses[skel.find_bone("Bip01 R Hand")]
			var ax := gestes.hand_axes("R", h.basis)
			var palm := ax.y.cross(ax.x)
			o.top_level = false
			if item == "couteau":
				o.transform = Transform3D(Basis(ax.y.cross(ax.x), ax.y, ax.x), h.origin + ax.x * .085 * _k + palm * .030)
			elif item == "arme":
				o.transform = Transform3D(Basis(ax.y.cross(ax.x), ax.y, ax.x), h.origin + ax.x * .075 * _k + palm * .032 + ax.y * .012)
			else:
				o.transform = Transform3D(Basis(ax.x.cross(-palm), ax.x, -palm), h.origin + ax.x * .125 * _k + palm * .030)
			_held_then = [now, o.global_position]
	if not _marks.is_empty():
		_show_marks()

## Son visage dit ce qu'il ressent.
func _express(now: float) -> void:
	if down():
		visage.mood = "mort" if now > fall_at + .5 else "peur"
	elif item in ["arme", "couteau"] and (held[item].visible or act_at < now) and quit_at == INF:
		visage.mood = "menace"
	else:
		visage.mood = "peur" if afraid() else "calme"
	visage.target = to_local(eye) if gestes.look_w > .3 and item != "telephone" else Vector3.INF
	visage.apply(skel, now)

## Vrai s'il a peur : il fuit, se terre, se rend ou lève les mains.
func afraid() -> bool:
	return pressed < 0 or yields or quit_at < INF or (item == "mains" and act_at < Tracker.now())

const PARTS := [["Pelvis", "Spine2", .155], ["Neck", "Head", .095], ["RUpperArm", "LUpperArm", .085], ["RUpperArm", "RForearm", .05],
	["LUpperArm", "LForearm", .05], ["RForearm", "RHand", .042], ["LForearm", "LHand", .042], ["RThigh", "RCalf", .08], ["LThigh", "LCalf", .08],
	["RCalf", "RFoot", .052], ["LCalf", "LFoot", .052], ["RFoot", "RToe0", .042], ["LFoot", "LToe0", .042]]

## Relève la place de ses membres, pour les ombres au sol et celles que les corps se font entre eux.
func _shadow() -> void:
	if _shoes.is_empty():
		_shoes = {"R": _shoe("R"), "L": _shoe("L")}
	var at := gestes.at
	var world := skel.global_transform
	limbs[0].resize(PARTS.size())
	limbs[1].resize(PARTS.size())
	for i in PARTS.size():
		var part: Array = PARTS[i]
		var from: Vector3 = at[part[0]].origin
		var to: Vector3 = at[part[1]].origin
		if part[1] == "Head":      # l'os s'arrête à la base du crâne
			from = to
			to += (to - at.Neck.origin).normalized() * .11
		elif part[1].ends_with("Toe0"):      # la chaussure, jusqu'à la semelle
			var shoe: Array = _shoes[part[1][0]]
			from = at[part[0]] * (shoe[0] as Vector3)
			to = at[part[0]] * (shoe[1] as Vector3)
		from = world * from
		to = world * to
		limbs[0][i] = Vector4(from.x, from.y, from.z, part[2])
		limbs[1][i] = Vector4(to.x, to.y, to.z, 0)
	var a := limbs[0].duplicate()
	var b := limbs[1].duplicate()
	var near: Personnage = null
	var best := 1.1
	for p: Personnage in _around:
		if p != self and p.visible and p.limbs[0].size() == PARTS.size() and p.global_position.distance_to(global_position) < best:
			best = p.global_position.distance_to(global_position)
			near = p
	if near:
		a = a + near.limbs[0]
		b = b + near.limbs[1]
	var count := a.size()
	a.resize(PARTS.size() * 2)
	b.resize(PARTS.size() * 2)
	for m in _cloth:
		m.set_shader_parameter("parts", count)
		m.set_shader_parameter("part_a", a)
		m.set_shader_parameter("part_b", b)

## Talon et bout de la chaussure dans le repère de l'os du pied, d'après la pose de repos, où la semelle est au sol.
func _shoe(side: String) -> Array:
	var foot := skel.get_bone_global_rest(skel.find_bone("Bip01 %s Foot" % side))
	var toe := skel.get_bone_global_rest(skel.find_bone("Bip01 %s Toe0" % side)).origin
	var ahead := Vector3(toe.x - foot.origin.x, 0, toe.z - foot.origin.z).normalized() * .035
	var inv := foot.affine_inverse()
	return [inv * (Vector3(foot.origin.x, .042, foot.origin.z) - ahead), inv * (Vector3(toe.x, .042, toe.z) + ahead)]

## Coup de pompe : la main gauche tire le garde-main puis le repousse, et le canon se relève un peu.
func _work_pump(now: float) -> void:
	var u := clampf((now - racked) / RACK, 0.0, 1.0)
	var back := smoothstep(.15, .45, u) * (1.0 - smoothstep(.55, .85, u))
	held.arme.get_node("Pompe").position.z = -Accessoires.PUMP * back
	var lift := smoothstep(.0, .3, u) * (1.0 - smoothstep(.7, 1.0, u)) * .55 if gestes.hands.R.has("pos") else 0.0
	if lift > 0.0:      # il bascule l'arme pour manœuvrer la pompe : on la voit alors de côté
		var turn := Quaternion(Vector3(-.75, .65, 0).normalized(), lift)
		var pivot: Vector3 = gestes.hands.R.pos
		for h in gestes.hands.values():
			h.f = turn * h.f
			h.k = turn * h.k
			h.pos = pivot + turn * (h.pos - pivot) - Vector3(0, .10, 0) * lift
	if back > 0.0 and gestes.hands.L.has("pos"):
		gestes.hands.L.pos.z -= Accessoires.PUMP * back
		gestes.bend.x -= .05 * back

## Vrai dès que l'objet dépasse du corps, vu depuis l'œil. Calcul exact sur la silhouette, donc à ne pas faire à chaque image.
func exposed(eye: Vector3) -> bool:
	if not held.has(item) or not held[item].visible or _history.is_empty():
		return false
	var pts := [Vector3(0, .056, .12), Vector3(0, .056, .06), Vector3(0, .056, .0), Vector3(0, .065, -.045)]
	if item == "arme" and long():
		pts = [Vector3(0, .056, .54), Vector3(0, .056, .42), Vector3(0, .05, .25), Vector3(0, .05, .1)]
	if item == "couteau":
		pts = [Vector3(0, .09, 0), Vector3(0, .13, 0), Vector3(0, .17, 0), Vector3(0, .20, 0)]
	if item == "telephone":
		pts = [Vector3(0, .065, 0), Vector3(.03, .02, 0), Vector3(-.03, .02, 0), Vector3(0, -.06, 0)]
	var skinned := _skinned(_history[-1][1])
	var inv := skel.global_transform.affine_inverse()
	var o := inv * eye
	var free := 0
	for p in pts:
		var q: Vector3 = inv * (held[item] as Node3D).to_global(p)
		var d := (q - o).normalized()
		var far := o.distance_to(q) - .005
		var clear := true
		for k in skinned.size():
			var out: PackedVector3Array = skinned[k]
			var idx: PackedInt32Array = _skin.surfaces[k].i
			for f in range(0, idx.size(), 3):
				var a := out[idx[f]]
				if absf(a.x - q.x) > .12 or absf(a.y - q.y) > .12:
					continue
				var r = Geometry3D.ray_intersects_triangle(o, d, a, out[idx[f + 1]], out[idx[f + 2]])
				if r != null and o.distance_to(r) < far:
					clear = false
					break
			if not clear:
				break
		free += int(clear)
	return free >= 2

## Milieu du thorax, qu'il soit debout ou accroupi.
func chest() -> Vector3:
	return skel.global_transform * gestes.at.Spine2.origin if gestes.at else position + Vector3(0, 1.2, 0)

func muzzle() -> Vector3:
	return held.arme.to_global(held.arme.get_meta("bouche"))

# --- impact -----------------------------------------------------------------------

## Garde la peau au repos pour les impacts, et la donne aussi au moteur (CUSTOM0) : les traces s'y repèrent et suivent le corps.
func _prepare_skin() -> void:
	var binds := []
	for i in _mesh.skin.get_bind_count():
		var b := _mesh.skin.get_bind_bone(i)
		if b < 0 or _mesh.skin.get_bind_name(i) != &"":
			b = skel.find_bone(_mesh.skin.get_bind_name(i))
		binds.append([b, _mesh.skin.get_bind_pose(i)])
	_skin.binds = binds
	_skin.surfaces = []
	var upright: Transform3D = skel.get_bone_global_rest(binds[0][0]) * binds[0][1]
	var mesh := ArrayMesh.new()
	for s in _mesh.mesh.get_surface_count():
		var a := _mesh.mesh.surface_get_arrays(s)
		var rest: PackedVector3Array = upright * (a[Mesh.ARRAY_VERTEX] as PackedVector3Array)
		_skin.surfaces.append({"v": a[Mesh.ARRAY_VERTEX], "rest": rest, "b": a[Mesh.ARRAY_BONES], "w": a[Mesh.ARRAY_WEIGHTS], "i": a[Mesh.ARRAY_INDEX]})
		a[Mesh.ARRAY_CUSTOM0] = rest.to_byte_array().to_float32_array()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	var fine := "res://assets/personnages/%s/fin.res" % id      # contours arrondis ; les impacts, eux, se calculent sur le maillage simple
	_mesh.mesh = load(fine) if ResourceLoader.exists(fine) else mesh
	_skin.trunk = [0.0, 0.0, 0.0, 0.0]      # avant et arrière du bassin, puis du thorax : le corps à terre repose dessus
	for s in _skin.surfaces:
		for v: Vector3 in s.rest:
			var part := 0 if v.y > 0.86 * _k and v.y < 1.0 * _k else (2 if v.y > 1.2 * _k and v.y < 1.42 * _k else -1)
			if part >= 0 and absf(v.x) < 0.1 * _k:
				_skin.trunk[part] = maxf(_skin.trunk[part], v.z)
				_skin.trunk[part + 1] = minf(_skin.trunk[part + 1], v.z)

## Côté touché : +1 à la gauche du personnage, -1 à sa droite.
func _side_of(bone: int, p: Vector3) -> float:
	var n := skel.get_bone_name(bone)
	if n.contains(" L "):
		return 1.0
	return -1.0 if n.contains(" R ") else signf(p.x - gestes.at.Spine2.origin.x + 0.0001)

## Zone d'un point de la peau, d'après l'os qui le porte et sa hauteur debout, au repos.
func zone_of(bone: int, y: float) -> String:
	var n := skel.get_bone_name(bone)
	for k in ["UpperArm", "Forearm", "Hand", "Finger"]:
		if n.contains(k):
			return "bras"
	y /= _k
	if y > 1.51 or n == "Bip01 Neck":
		return "tête"
	if y > 1.25:
		return "thorax"
	if y > 1.03:
		return "ventre"
	return "bassin" if y > 0.82 else "jambe"

## Sommets du corps pour une pose donnée, par surface, dans le repère du squelette.
func _skinned(poses: Array) -> Array:
	var mats: Array[Transform3D] = []
	for b in _skin.binds:
		mats.append(poses[b[0]] * b[1])
	var res := []
	for s in _skin.surfaces:
		var v: PackedVector3Array = s.v
		var bones: PackedInt32Array = s.b
		var weights: PackedFloat32Array = s.w
		var n := bones.size() / v.size()
		var out := PackedVector3Array()
		out.resize(v.size())
		for i in v.size():
			var p := Vector3.ZERO
			for j in range(i * n, i * n + n):
				var w := weights[j]
				if w > 0.0:
					p += (mats[bones[j]] * v[i]) * w
			out[i] = p
		res.append(out)
	return res

## Image affichée à l'instant t.
func _shown(t: float) -> Array:
	var shown: Array = _history[0]
	for h in _history:
		if h[0] <= t:
			shown = h
	return shown

## m, entre une ligne de tir et le corps tel qu'il était affiché à l'instant t.
func clearance(origin: Vector3, dir: Vector3, t: float) -> float:
	var shown := _shown(t)
	var place: Transform3D = shown[2]
	var o := place.affine_inverse() * origin
	var d := (place.affine_inverse().basis * dir).normalized()
	var least := INF
	for out: PackedVector3Array in _skinned(shown[1]):
		for v in out:
			least = minf(least, (v - o).cross(d).length_squared())
	return sqrt(least) * scale.x

## Rayon (repère monde) contre la silhouette telle qu'elle était affichée à l'instant t. Vide si à côté.
## Un tir qui traverse un bras puis la tête ou le tronc compte pour ce qui est derrière.
func hit(origin: Vector3, dir: Vector3, t: float) -> Dictionary:
	if _history.is_empty():
		return {}
	var shown := _shown(t)
	var poses: Array = shown[1]
	var place: Transform3D = shown[2]
	var inv := place.affine_inverse()
	var o := inv * origin
	var d := (inv.basis * dir).normalized()
	var skinned := _skinned(poses)
	var best := {}
	var first := {}      # ce que la balle touche d'abord : souvent les bras de quelqu'un qui vise
	for k in skinned.size():
		var out: PackedVector3Array = skinned[k]
		var rest: PackedVector3Array = _skin.surfaces[k].rest
		var bones: PackedInt32Array = _skin.surfaces[k].b
		var weights: PackedFloat32Array = _skin.surfaces[k].w
		var idx: PackedInt32Array = _skin.surfaces[k].i
		var n := bones.size() / out.size()
		for f in range(0, idx.size(), 3):
			var a := out[idx[f]]
			var b := out[idx[f + 1]]
			var c := out[idx[f + 2]]
			var r = Geometry3D.ray_intersects_triangle(o, d, a, b, c)
			if r == null:
				continue
			var share := Geometry3D.get_triangle_barycentric_coords(r, a, b, c)
			var i := idx[f + share.max_axis_index()]
			var top := i * n
			for j in range(i * n, i * n + n):
				if weights[j] > weights[top]:
					top = j
			var bone: int = _skin.binds[bones[top]][0]
			var still := rest[idx[f]] * share.x + rest[idx[f + 1]] * share.y + rest[idx[f + 2]] * share.z
			var h := {"zone": zone_of(bone, still.y), "bone": bone, "dist": o.distance_to(r), "rest": still, "at": r, "normal": (b - a).cross(c - a).normalized()}
			if first.is_empty() or h.dist < first.dist:
				first = h
			var better: bool = best.is_empty() or (h.zone in EFFECTIVE and best.zone not in EFFECTIVE)
			if better or ((h.zone in EFFECTIVE) == (best.zone in EFFECTIVE) and h.dist < best.dist):
				best = h
	if best.is_empty():
		return best
	var pose: Transform3D = poses[best.bone]
	best.local = pose.affine_inverse() * (best.at as Vector3)
	best.normal = pose.basis.orthonormalized().inverse() * (best.normal * -signf((best.normal as Vector3).dot(d)))
	best.world = place * (best.at as Vector3)
	best.entry = {"zone": first.zone, "rest": first.rest, "world": place * (first.at as Vector3)}
	best.side = _side_of(best.bone, best.at)
	best.back = d.z > 0.0      # touché de dos
	best.part = "haut" if skel.get_bone_name(best.bone).contains("UpperArm") else "main"      # pour un bras : haut, ou main et avant-bras
	best.armed = best.zone == "bras" and best.side < 0.0 and held.has(item) and held[item].visible and _drop_at == INF
	return best

# --- traces -----------------------------------------------------------------------

const MARKS := 12          # au plus, les plus récentes
const BLOOD := Color("7d130d")
const PLAIN := Color("191715")      # sans traces de sang : simple point sombre
## Rayon final de la tache, en m : plus large que la main portée à la blessure, sinon on ne la verrait pas.
const STAIN := {"tête": 0.011, "bras": 0.030, "jambe": 0.050}

## Montre un impact rendu par hit() : trace sur la peau et brume, ou poussière neutre sans traces de sang.
func show_hit(h: Dictionary, dir: Vector3, decor: Decor) -> void:
	mark(h)
	if h.entry.rest.distance_to(h.rest) > 0.05:      # la balle a traversé un bras : c'est là que le tireur regarde
		mark(h.entry)
	if Session.blood:
		_mist(h.entry.world - dir * .05)
	else:
		decor.puff(h.entry.world - dir * .05, Color("8d8782"))

## Trace à l'endroit touché ; elle suit la peau.
func mark(h: Dictionary) -> void:
	var size: float = STAIN.get(h.zone, _rng.randf_range(0.055, 0.070)) if Session.blood else 0.013
	_marks.append({"rest": h.rest, "size": size, "t": Tracker.now()})
	if _marks.size() > MARKS:
		_marks.pop_front()
	_stains.set_shader_parameter("tint", BLOOD if Session.blood else PLAIN)
	_show_marks()

## La tache est nette dès l'impact, puis imbibe le tissu pendant quelques secondes.
func _show_marks() -> void:
	var now := Tracker.now()
	var a := PackedVector4Array()
	for m in _marks:
		var age := maxf(now - m.t, 0.0)
		var r: float = lerpf(minf(0.012, m.size), m.size, 0.55 * (1.0 - exp(-age / 0.15)) + 0.45 * (1.0 - exp(-age / 1.5)))
		a.append(Vector4(m.rest.x, m.rest.y, m.rest.z, r))
	_stains.set_shader_parameter("count", a.size())
	a.resize(MARKS)
	_stains.set_shader_parameter("mark", a)

## Brume et gouttelettes, brèves. Leur taille suit celle de l'image : visibles aussi quand la personne est loin.
func _mist(at: Vector3) -> void:
	var cam := get_viewport().get_camera_3d()
	var tall := 2.6 if cam == null else 2.0 * cam.global_position.distance_to(at) * tan(deg_to_rad(cam.fov / 2.0))
	add_child(Nuage.new(at, Color(BLOOD, .8), clampf(tall * .09, .24, .5), .45, 24))
