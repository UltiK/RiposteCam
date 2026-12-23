extends Stand3D
## Attaque au couteau : arme au holster ou basse, dégainer et arrêter l'agresseur avant le contact.
## La distance de départ s'adapte : 1 m de moins après un succès, 1 m de plus après un échec. Quelques passants sans arme.
## Sur un petit écran, le champ est élargi (38° au moins) pour garder l'agresseur dans l'image jusqu'au contact.

const FOV := 38.0
const START_M := 10.0
const MIN_M := 5.0
const MAX_M := 16.0
const STOWED := 0.8        # s, durée pendant laquelle l'arme doit rester hors de l'écran avant une attaque

var start_m := START_M
var _deck: Array = []
var _armed_from := -1.0    # depuis quand l'arme est hors de l'écran
var _wait := 0.0

func _ready() -> void:
	count = 10
	intro = "Arme au holster. Dégainez et tirez si on vous attaque au couteau"
	_open(_fit(clampf(real_fov(), FOV, 60.0)), MAX_M + 4.0, Vector2(1.05, 5.0))
	for i in count:
		_deck.append("couteau" if i < 7 else ("telephone" if i == 7 else "mains"))
	_deck = shuffled(_deck)

## Arme rangée ou canon hors de l'écran. À la souris, rien à vérifier.
func stowed() -> bool:
	return not Tracker.connected or not Tracker.valid or not Rect2(0, 0, 1, 1).has_point(Tracker.aim)

func _spawn(t: float) -> void:
	var item: String = _deck[rounds.size()]
	_enter(item, false, _spot(start_m, .18 * start_m, start_m - 1.8), start_m, t)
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
		start_m = clampf(start_m + (-1.0 if cur.outcome == "touchée" else (1.0 if cur.outcome == "manquée" else 0.0)), MIN_M, MAX_M)
	return r

func _resolve(s: Dictionary, h: Dictionary, t: float) -> void:
	super(s, h, t)
	if cur.outcome == "touchée":
		cur.stop_m = Vector2(person.position.x, person.position.z).length()
		_say("Arrêté à %.1f m en %.2f s" % [cur.stop_m, cur.stop], true, s.pos)

func _result() -> Dictionary:
	return {"mode": "assaut", "version": 1, "rounds": rounds}

func _hud() -> void:
	if not cur.is_empty() and cur.outcome == "" and person.act_at == INF and not stowed():
		banner("Rangez l'arme ou baissez le canon", size.y * .12)
	if not cur.is_empty():
		text("Départ à %d m" % roundi(cur.dist), Vector2(50, 116), 28, Color(1, 1, 1, .6))
