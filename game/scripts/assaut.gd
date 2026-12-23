class_name Assaut
extends Stand3D
## Attaque au couteau : arme au holster ou basse, dégainer et arrêter l'agresseur avant le contact. Quelques passants sans arme.
## Trois niveaux. La distance de départ s'adapte : 1 m de moins après un succès, 1 m de plus après un échec.
## Sur un petit écran, le champ est élargi (38° au moins) pour garder l'agresseur dans l'image jusqu'au contact.

## start : premier départ, en m ; near et far : bornes des suivants. pace : allure, 1 = course réelle ; hold : s, couteau montré
## avant la course ; hits : impacts au thorax nécessaires, au plus ; calm : passants ; help : consignes affichées jusqu'à la première
## attaque, avant puis après la sortie du couteau.
const LEVELS := {
	"decouverte": {"name": "Découverte", "start": 14.0, "near": 10.0, "far": 16.0, "pace": 0.55, "hold": 1.0, "hits": 1, "calm": 2,
		"about": "Il montre son couteau et court lentement.\nUn impact au thorax suffit.",
		"help": ["Arme rangée, observez ses mains", "Couteau : dégainez et tirez au thorax"]},
	"entrainement": {"name": "Entraînement", "start": 13.0, "near": 9.0, "far": 15.0, "pace": 1.0, "hold": 0.4, "hits": 2, "calm": 3,
		"about": "Il sort son couteau et court à vitesse réelle.\nUn ou deux impacts au thorax."},
	"reel": {"name": "Réel", "start": 10.0, "near": 6.0, "far": 12.0, "pace": 1.0, "hold": 0.0, "hits": 3, "calm": 3,
		"about": "Il court dès que son couteau sort.\nUn à trois impacts au thorax."},
}
const ATTACKS := 7
const FOV := 38.0
const BACK := 20.0         # m, mur du fond
const STOWED := 0.8        # s, durée pendant laquelle l'arme doit rester hors de l'écran avant une attaque

var level: Dictionary = LEVELS[Session.level]
var start_m: float = level.start
var _deck: Array = []
var _armed_from := -1.0    # depuis quand l'arme est hors de l'écran
var _wait := 0.0

## Temps entre le couteau visible et le contact, en s, élan à 13 m/s² compris. speed : course réelle, en m/s (5,6 en moyenne).
static func time_left(l: Dictionary, dist: float, speed := 5.6) -> float:
	var top: float = speed * l.pace
	return l.hold + top / 26.0 + (dist - Personnage.CONTACT) / top

func _ready() -> void:
	count = ATTACKS + level.calm
	intro = "Arme au holster. Dégainez et tirez si on vous attaque au couteau"
	_open(_fit(clampf(real_fov(), FOV, 60.0)), BACK, Vector2(1.05, 5.0))
	for i in count:
		_deck.append("couteau" if i < ATTACKS else ("telephone" if i == ATTACKS else "mains"))
	_deck = shuffled(_deck)

func _resistance() -> int:
	return mini(super(), level.hits)

## Arme rangée ou canon hors de l'écran. À la souris, rien à vérifier.
func stowed() -> bool:
	return not Tracker.connected or not Tracker.valid or not Rect2(0, 0, 1, 1).has_point(Tracker.aim)

func _spawn(t: float) -> void:
	var item: String = _deck[rounds.size()]
	_enter(item, false, _spot(start_m, .18 * start_m, start_m - 1.8), start_m, t)
	person.pace = level.pace
	person.hold = level.hold
	cur.drawn = null
	_wait = rng.randf_range(1.5, 5.0)
	_armed_from = -1.0

func _advance(t: float) -> void:
	if person.act_at == INF:
		# L'attaque ne part que si l'arme est rangée depuis assez longtemps, après un délai imprévisible.
		if not stowed():
			_armed_from = -1.0
		elif _armed_from < 0:
			_armed_from = t
		if _armed_from > 0 and t - _armed_from > maxf(STOWED, _wait):
			person.act_at = t
		return
	if cur.drawn == null and cur.seen > 0 and Tracker.connected and not stowed():
		cur.drawn = t - cur.seen
	if not cur.threat:
		if t > person.done_at() + 1.8:
			_conclude("correct", t, 0.0)
		return
	if cur.struck_at < 0 and Vector2(person.position.x, person.position.z).length() <= Personnage.CONTACT + 0.02:
		cur.struck_at = t
	if cur.struck_at > 0 and t - cur.struck_at > LATE:
		_conclude("manquée", t, 1.0)
		_say("Il vous a atteint", false, Vector2(.5, .2))

func _extra() -> Dictionary:
	var r := {"draw_s": cur.drawn, "stop_m": null}
	if cur.outcome == "touchée":
		r.stop_m = snappedf(cur.stop_m, .1)
	if cur.threat:
		start_m = clampf(start_m + (-1.0 if cur.outcome == "touchée" else (1.0 if cur.outcome == "manquée" else 0.0)), level.near, level.far)
	return r

func _resolve(s: Dictionary, h: Dictionary, t: float) -> void:
	super(s, h, t)
	if cur.outcome == "touchée":
		cur.stop_m = Vector2(person.position.x, person.position.z).length()
		_say("%s à %.1f m en %.2f s" % [person.how.capitalize(), cur.stop_m, cur.stop], true, s.pos)

func _result() -> Dictionary:
	return {"mode": "assaut", "version": 2, "level": Session.level, "place": Session.place, "rounds": rounds}

func _hud() -> void:
	if cur.is_empty():
		return
	if cur.outcome == "" and person.act_at == INF and not stowed():
		banner("Rangez l'arme ou baissez le canon", size.y * .12)
	elif cur.outcome == "" and level.has("help") and not rounds.any(func(x): return x.threat):
		banner(level.help[int(cur.seen > 0)], size.y * .12)
	text("%s, départ à %d m" % [level.name, roundi(cur.dist)], Vector2(50, 116), 28, Color(1, 1, 1, .6))
