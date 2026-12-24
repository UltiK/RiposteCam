class_name Chargeur
extends Node
## Chargeur de quinze cartouches, comme celui du M9. Vide, la détente claque sans effet. On recharge à tout moment en changeant de chargeur,
## arme penchée : la caméra reconnaît le geste. Secours, si elle l'a manqué et que le chargeur est vide : sortir l'arme de l'écran une
## demi-seconde. À la souris, clic droit ou touche R.

signal loaded              # rechargement terminé

const FULL := 15
const TIME := 1.15         # s, durée du rechargement quand le geste n'est pas vu
const OUT_FOR := .5        # s hors de l'écran avant de recharger
const LOW := 5             # coups : il est temps de recharger
const TOLD := 1.2          # s, « Rechargé » à l'écran
var left := FULL
var fired := 0
var idle := false          # vrai quand l'exercice est suspendu : rien n'est compté ni rechargé
var may := func() -> bool: return left == 0      # vrai si sortir l'arme de l'écran recharge
var _ready_at := INF       # fin du rechargement en cours
var _out_at := INF         # depuis quand l'arme est hors de l'écran
var _asked := false        # rechargement demandé à la souris ou au clavier
var _seen_at := -10.0      # dernier changement de chargeur vu par la caméra

func _ready() -> void:
	Tracker.bang.connect(_spend)
	Tracker.click.connect(func(): Ambiance.play("vide"))
	Tracker.reload.connect(_changed)
	tree_exiting.connect(func(): Tracker.dry = false)

func _spend() -> void:
	if not idle:
		fired += 1
		fill(left - 1)

## Chargeur changé sous l'œil de la caméra : le geste a pris son temps, rien à attendre de plus.
func _changed() -> void:
	if not idle and (left < FULL or busy()):
		_seen_at = Tracker.now()
		fill()
		loaded.emit()

## Le dernier coup n'en était pas un : la cartouche est rendue.
func unfire() -> void:
	if not idle and not busy():
		fired -= 1
		fill(mini(left + 1, FULL))

func fill(n := FULL) -> void:
	left = n
	_ready_at = INF
	_out_at = INF
	_asked = false
	Tracker.dry = n <= 0

func busy() -> bool:
	return _ready_at < INF

func _process(_d: float) -> void:
	var t := Tracker.now()
	if idle:
		return
	if busy():
		if t >= _ready_at:
			fill()
			loaded.emit()
		return
	if not Tracker.connected or Tracker.leaning or (Tracker.valid and Rect2(-.03, -.03, 1.06, 1.06).has_point(Tracker.aim)):
		_out_at = INF
	elif _out_at == INF:
		_out_at = t
	if left < FULL and (_asked or (t > _out_at + OUT_FOR and may.call())):
		_ready_at = t + TIME
		Tracker.dry = true
		Ambiance.play("recharge")
	_asked = false

func _input(e: InputEvent) -> void:
	if (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT) or (e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_R):
		_asked = true

## Les cartouches restantes, en bas à droite de l'écran, et quoi faire quand il n'y en a plus.
func show_on(s: Stand3D) -> void:
	var at := s.size - Vector2(386, 96)
	s.draw_rect(Rect2(at, Vector2(350, 60)), Color(0, 0, 0, .5))
	for i in FULL:
		s.draw_rect(Rect2(at + Vector2(18 + i * 16, 12), Vector2(9, 36)), ScreenBase.INK if i < left and not busy() else Color(1, 1, 1, .16))
	s.text("…" if busy() else str(left), at + Vector2(260, 42), 36, ScreenBase.INK if left > LOW else ScreenBase.BAD, HORIZONTAL_ALIGNMENT_RIGHT, 72)
	if busy():
		s.draw_rect(Rect2(at + Vector2(18, 12), Vector2(249.0 * (1.0 - (_ready_at - Tracker.now()) / TIME), 36)), Color(ScreenBase.ACCENT, .8))
	elif left == 0:
		var how := "clic droit ou R"
		if Tracker.connected:
			how = "sortez l'arme de l'écran" if Tracker.status.get("mode") == "photo" else "changez de chargeur, arme penchée"
		s.banner("Chargeur vide : " + how, s.size.y * .82)
	elif Tracker.now() - _seen_at < TOLD:
		s.draw_rect(Rect2(at + Vector2(0, -56), Vector2(164, 48)), Color(0, 0, 0, .5))
		s.text("Rechargé", at + Vector2(18, -21), 30, ScreenBase.GOOD)
