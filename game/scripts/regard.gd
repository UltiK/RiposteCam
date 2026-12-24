class_name Regard
extends RefCounted
## Ce que la caméra voit et ce que le suivi en tire : dessin et mesures, pour les écrans de débogage et des périphériques.
## L'image est en miroir : la droite du tireur est à droite.

const BONES := [["epaule_g", "epaule_d"], ["epaule_g", "coude_g"], ["coude_g", "poignet_g"], ["epaule_d", "coude_d"], ["coude_d", "poignet_d"],
	["epaule_g", "hanche_g"], ["epaule_d", "hanche_d"], ["hanche_g", "hanche_d"], ["hanche_g", "genou_g"], ["hanche_d", "genou_d"], ["genou_g", "cheville_g"], ["genou_d", "cheville_d"]]
const BLUE := Color("4aa3ff")
const SURE := .4           # visibilité à partir de laquelle un point du corps compte
const UPRIGHT := .10       # m de côté : en deçà, on se tient droit
const TALL := .12          # m de moins que debout : en deçà, on est debout
const CRISP := 5.0         # pixels de flou : la visée reste juste
const BLURRED := 10.0      # et au-delà, l'erreur dépasse le centimètre
const LEVEL := 4.0         # degrés : en deçà, ni l'arme ni les épaules ne penchent

## Dessine la vue dans ce cadre, sans la déformer.
static func paint(c: CanvasItem, frame: Rect2) -> void:
	c.draw_rect(frame, Color(0, 0, 0, .55))
	var font := ThemeDB.fallback_font
	if Tracker.view_image == null:
		var why := "Suivi non lancé" if not Tracker.connected else ("Ouverture de la caméra…" if Tracker.status.get("opening", false) else "En attente de l'image")
		c.draw_string(font, frame.position + Vector2(0, frame.size.y / 2 + 8), why, HORIZONTAL_ALIGNMENT_CENTER, frame.size.x, 24, ScreenBase.MUTED)
		return
	var r := fitted(frame, Tracker.view_image.get_size())
	c.draw_set_transform(Vector2(r.end.x, r.position.y), 0, Vector2(-1, 1))
	c.draw_texture_rect(Tracker.view_image, Rect2(Vector2.ZERO, r.size), false)
	c.draw_set_transform(Vector2.ZERO)
	var at := func(p) -> Vector2: return r.position + Vector2(1.0 - p[0], p[1]) * r.size
	var inside := func(p) -> bool: return p[0] >= 0 and p[0] <= 1 and p[1] >= 0 and p[1] <= 1
	var body: Dictionary = Tracker.view.get("body", {})
	for k in BONES:
		if body.has(k[0]) and body.has(k[1]) and body[k[0]][2] > SURE and body[k[1]][2] > SURE and inside.call(body[k[0]]) and inside.call(body[k[1]]):
			c.draw_line(at.call(body[k[0]]), at.call(body[k[1]]), BLUE, 3, true)
	for n in ["oreille_g", "oreille_d", "nez"]:
		if body.has(n) and body[n][2] > SURE and inside.call(body[n]):
			c.draw_circle(at.call(body[n]), 4, BLUE)
	var tags: Dictionary = Tracker.view.get("tags", {})
	for i in tags:
		var q := PackedVector2Array(tags[i].map(at))
		q.append(q[0])
		c.draw_polyline(q, ScreenBase.GOOD, 3, true)
	if Tracker.view.has("barrel"):
		var b: Array = Tracker.view.barrel
		if b.all(inside):
			c.draw_line(at.call(b[0]), at.call(b[1]), ScreenBase.BAD, 4, true)
			c.draw_circle(at.call(b[1]), 6, ScreenBase.BAD)

static func fitted(frame: Rect2, picture: Vector2) -> Rect2:
	var s := picture * minf(frame.size.x / picture.x, frame.size.y / picture.y)
	return Rect2(frame.position + (frame.size - s) / 2, s)

static func _side(v: float, right := "à droite", left := "à gauche") -> String:
	return right if v > 0 else left

## Mesures de l'arme : [nom, valeur, couleur].
static func weapon() -> Array:
	if not Tracker.connected:
		return [["Suivi", "non lancé, la souris remplace l'arme", ScreenBase.MUTED]]
	var v: Dictionary = Tracker.view
	var tags: int = v.get("tags", {}).size()
	if not v.has("place"):
		return [["Suivi", "arme non vue" + (", 1 marqueur sur 2" if tags == 1 else ""), ScreenBase.BAD]]
	var by: String = "photo" if v.source == "photo" else "marqueurs, %d sur 2" % tags
	var p := Tracker.aim
	var on := Tracker.valid and Rect2(0, 0, 1, 1).has_point(p)
	var roll := float(v.get("roll", 0.0))
	return [["Suivi", by, ScreenBase.GOOD if v.source == "photo" or tags == 2 else ScreenBase.ACCENT],
		["Vise", "x %d %%, y %d %%" % [roundi(p.x * 100), roundi(p.y * 100)] if on else "hors de l'écran", ScreenBase.INK if on else ScreenBase.ACCENT],
		["Distance", "%d cm de l'écran" % roundi(v.place[2]), ScreenBase.INK],
		["Place", "%d cm %s, %d cm %s" % [absi(roundi(v.place[0])), _side(v.place[0]), absi(roundi(v.place[1])),
			"en haut" if v.place[1] > 0 else "en bas"], ScreenBase.INK],
		["Inclinaison", "rechargement, %d° %s" % [absi(roundi(roll)), _side(roll)] if Tracker.leaning else
			("droite" if absf(roll) < LEVEL else "%d° %s" % [absi(roundi(roll)), _side(roll)]), ScreenBase.ACCENT if Tracker.leaning else ScreenBase.INK]]

## Netteté de l'arme en mouvement, sur les dix dernières secondes (voir motion.py).
static func motion() -> Array:
	var m: Dictionary = Tracker.view.get("motion", {})
	if not Tracker.connected or m.is_empty():
		return []
	var good := ScreenBase.GOOD
	var out := []
	if m.has("blur"):
		out.append(["Flou", "%d px au plus en 10 s" % roundi(m.blur), good if m.blur <= CRISP else ScreenBase.ACCENT if m.blur <= BLURRED else ScreenBase.BAD])
	if m.has("exposure"):
		var speed := 1.0 / maxf(m.exposure, 1e-4)
		out.append(["Obturateur", "1/400 s ou plus court" if speed > 400 else "environ 1/%d s" % (roundi(speed / 10) * 10) + (", éclairez plus" if speed < 200 else ""),
			good if speed >= 200 else ScreenBase.ACCENT if speed >= 100 else ScreenBase.BAD])
	else:
		out.append(["Obturateur", "bougez l'arme vivement", ScreenBase.MUTED])
	if m.has("lost"):
		var lost: float = m.lost * 100
		out.append(["Pertes", "aucune" if lost == 0 else "%s %% des images, %d ms au plus" % [ScreenBase.num(lost, 1), roundi(m.hole * 1000)],
			good if lost < 1 else ScreenBase.ACCENT if lost < 5 else ScreenBase.BAD])
	return out

## Mesures du tireur, d'après sa tête (voir Penche) et ses épaules.
static func player(lean: Penche) -> Array:
	if not Tracker.connected:
		return [["Corps", "suivi non lancé", ScreenBase.MUTED]]
	if not lean.seen():
		return [["Corps", "tête non vue", ScreenBase.BAD]]
	var tilt := float(Tracker.view.get("shoulders", 0.0))
	return [["Corps", "suivi, %d images/s" % Tracker.status.get("body_fps", 0), ScreenBase.GOOD],
		["Posture", posture(lean), ScreenBase.INK if lean.ready else ScreenBase.ACCENT],
		["Hauteur", "debout" if lean.drop < TALL else "accroupi, %d cm plus bas" % roundi(lean.drop * 100), ScreenBase.INK],
		["Épaules", "droites" if absf(tilt) < LEVEL else "%d° %s" % [absi(roundi(tilt)), _side(-tilt)], ScreenBase.INK]]

static func posture(lean: Penche) -> String:
	if not lean.ready:
		return "tenez-vous droit, sans bouger"
	return "droit" if absf(lean.x) < UPRIGHT else "penché %s, %d cm" % [_side(lean.x), roundi(absf(lean.x) * 100)]

## Lignes de mesures, à partir de ce point. Renvoie la hauteur occupée.
static func rows(c: CanvasItem, lines: Array, at: Vector2, font_size: int, tab: float) -> float:
	var y := 0.0
	for l in lines:
		y += font_size * 1.4
		c.draw_string(ThemeDB.fallback_font, at + Vector2(0, y), l[0], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ScreenBase.MUTED)
		c.draw_string(ThemeDB.fallback_font, at + Vector2(tab, y), l[1], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, l[2])
	return y

## Où est la tête, de 60 cm à gauche à 60 cm à droite.
static func gauge(c: CanvasItem, lean: Penche, r: Rect2) -> void:
	c.draw_rect(r, Color(1, 1, 1, .10))
	var zone := UPRIGHT / Penche.MOST * r.size.x
	c.draw_rect(Rect2(r.get_center().x - zone / 2, r.position.y, zone, r.size.y), Color(ScreenBase.GOOD, .35))
	if lean.ready and lean.seen():
		var x := r.get_center().x + lean.x / Penche.MOST * r.size.x / 2
		c.draw_rect(Rect2(x - 3, r.position.y - 5, 6, r.size.y + 10), ScreenBase.INK)
