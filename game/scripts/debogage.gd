class_name Debogage
extends Control
## Fenêtre de débogage par-dessus un exercice : image de la caméra, suivi de l'arme et du tireur. Touche B pour l'ouvrir ou la fermer.

const BOX := Vector2(440, 247.5)
const SMALL := 20
var active := false        # vrai seulement pendant un exercice
var open := false
var _screen: Control       # l'exercice en cours
var _lean: Penche          # le nôtre, si l'exercice ne suit pas déjà la tête

func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	z_index = 90

func start(on_exercise: bool, screen: Control) -> void:
	active = on_exercise
	_screen = screen
	_follow()

func toggle() -> void:
	open = not open
	_follow()

## Un exercice qui suit déjà la tête : on montre sa mesure, sans jamais couper son suivi.
func _follow() -> void:
	var own: bool = _screen.get("lean") != null
	var needed := active and open and not own
	if _lean and not needed:
		_lean = null
		if not (active and own):
			Tracker.send({"cmd": "lean", "on": false})
	elif needed and not _lean:
		_lean = Penche.new()
		_lean.follows = Penche.PLACE

func _process(delta: float) -> void:
	if active and open:
		Tracker.watch()
		if _lean:
			_lean.step(delta)
	queue_redraw()

func _draw() -> void:
	if not (active and open) or not is_instance_valid(_screen):
		return
	var lean: Penche = _lean if _lean else _screen.lean
	var at := Vector2(size.x - BOX.x - 24, 24)
	var lines := Regard.weapon() + Regard.motion()
	var body := Regard.player(lean)
	var st := Tracker.status
	var tall := BOX.y + (lines.size() + body.size() + 1) * SMALL * 1.4 + 52
	draw_rect(Rect2(at - Vector2(12, 12), Vector2(BOX.x + 24, tall + 12)), Color(ScreenBase.BG, .82))
	Regard.paint(self, Rect2(at, BOX))
	var y := BOX.y
	if Tracker.connected:
		y += Regard.rows(self, [["Caméra", "%d images/s, %s ms de calcul" % [st.get("fps", 0), ScreenBase.num(st.get("compute_ms", 0.0), 1)], ScreenBase.INK]],
			at + Vector2(0, y), SMALL, 118)
	y += Regard.rows(self, lines, at + Vector2(0, y), SMALL, 118)
	y += Regard.rows(self, body, at + Vector2(0, y), SMALL, 118)
	Regard.gauge(self, lean, Rect2(at + Vector2(0, y + 18), Vector2(BOX.x, 10)))
