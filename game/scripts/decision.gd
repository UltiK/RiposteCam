extends Stand3D
## Décision : une personne à la fois. Tirer seulement si elle présente une arme, et jusqu'à ce qu'elle soit arrêtée.
## Le temps de réaction part de l'instant où l'arme sort de derrière le corps, pas de l'apparition de la personne.
## La salle est vue à l'échelle réelle depuis la position du tireur (largeur d'écran et distance du menu).

var _deck: Array = []
var _his := OmniLight3D.new()      # éclair de son arme
var _his_at := -10.0
var _near := 5.0           # distance à laquelle une personne tient juste dans l'image

func _ready() -> void:
	intro = "Tirez uniquement si la personne présente une arme, jusqu'à l'arrêter"
	var fov := _fit(clampf(real_fov(), 5.0, 60.0))
	_near = maxf(2.15 / (2.0 * tan(deg_to_rad(fov / 2.0))), 3.0)
	_open(fov, _near * 1.45 + 3.5, Vector2(1.0, _near * 1.15))
	_his.light_color = Color("ffd9a0")
	_his.omni_range = 6.0
	_his.visible = false
	add_child(_his)
	# Moitié de menaces, un tiers d'hésitations, dans un ordre imprévisible.
	for i in count:
		_deck.append({"item": "arme" if i < count / 2 else ("telephone" if i % 2 == 0 else "mains"), "hesitates": rng.randf() < 0.35})
	_deck = shuffled(_deck)

func _spawn(t: float) -> void:
	var d: Dictionary = _deck[rounds.size()]
	var dist := _near * rng.randf_range(1.0, 1.45)
	_enter(d.item, d.hesitates, _spot(dist, .55 * dist * _tan * _aspect()), dist, t)
	person.act_at = t + rng.randf_range(1.2, 3.8)
	cur.fires_in = rng.randf_range(1.5, 2.2)

func _process(delta: float) -> void:
	super(delta)
	_his.visible = Tracker.now() - _his_at < 0.05
	_decor.glow(1, _his.position, 5.0 if _his.visible else 0.0)

func _advance(t: float) -> void:
	if not cur.threat:
		if t > person.done_at() + 2.2:
			_conclude("correct", t, 0.0)
		return
	if cur.seen > 0 and cur.struck_at < 0 and t - cur.seen > cur.fires_in:
		cur.struck_at = t
		_his_at = t
		_his.position = person.muzzle()
		Nuage.shot(self, _his.position, (_decor.eye - _his.position).normalized())
		person.recoil(t)
		Sons.enemy_shot()
	# Votre tir a pu partir juste avant le sien : on laisse le temps au suivi de l'annoncer.
	if cur.struck_at > 0 and t - cur.struck_at > LATE:
		_conclude("manquée", t, 1.0)
		_say("Il a tiré avant d'être arrêté", false, Vector2(.5, .2))

## Un impact retarde son tir, surtout s'il tombe à genoux ou s'il est touché à un bras.
func _on_wound(h: Dictionary) -> void:
	cur.fires_in += 0.9 if person.kneel_at == h.t else {"bras": 0.55, "ventre": 0.5}.get(h.zone, 0.35)

func _result() -> Dictionary:
	return {"mode": "decision", "version": 3, "rounds": rounds}
