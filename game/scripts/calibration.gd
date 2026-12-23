extends ScreenBase
## 1. apprentissage du son du tir ; 2. neuf cibles à viser et tirer.

const GRID := [Vector2(.5, .5), Vector2(.12, .14), Vector2(.88, .14), Vector2(.88, .86), Vector2(.12, .86),
	Vector2(.5, .14), Vector2(.88, .5), Vector2(.5, .86), Vector2(.12, .5)]
var step := "son"
var learned := 0
var total := 8
var index := 0
var result := {}
var warning := ""
var started := false

func _ready() -> void:
	Tracker.message.connect(_on_message)

func _process(d: float) -> void:
	super(d)
	if Tracker.connected and not started:
		started = true
		Tracker.send({"cmd": "learn"})

func _next_target() -> void:
	Tracker.send({"cmd": "calib_target", "x": GRID[index].x, "y": GRID[index].y})

func _on_message(m: Dictionary) -> void:
	match m.get("type", ""):
		"learn":
			learned = int(m.count)
			total = int(m.total)
		"learn_done":
			step = "cibles"
			Tracker.send({"cmd": "calib_start"})
			_next_target()
		"calib_shot":
			if step != "cibles":
				return
			if not m.valid:
				warning = "Arme non vue au moment du tir : recommencez cette cible"
				return
			warning = ""
			index += 1
			if index < GRID.size():
				_next_target()
			else:
				step = "calcul"
				Tracker.send({"cmd": "calib_finish"})
		"calib_done":
			step = "fin"
			result = m

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	if not Tracker.connected:
		centered("Le programme de suivi n'est pas lancé", size.y * .45, 44)
		centered("Terminal : ripostecam jouer", size.y * .52, 30, MUTED)
		return
	match step:
		"son":
			centered("Apprentissage du son", size.y * .38, 52)
			centered("Tirez %d fois à sec, au calme, sans viser de cible" % total, size.y * .46, 32, MUTED)
			centered("%d / %d" % [learned, total], size.y * .58, 80, ACCENT)
		"cibles":
			centered("Visez le centre de la cible et tirez  (%d / %d)" % [index + 1, GRID.size()], size.y * .32, 32, MUTED)
			var c := to_px(GRID[index])
			for r in [60, 38, 16]:
				draw_arc(c, r, 0, TAU, 64, INK, 2.5, true)
			draw_circle(c, 6, BAD)
			if warning:
				centered(warning, size.y * .40, 28, BAD)
		"calcul":
			centered("Calcul en cours", size.y * .5, 44)
		"fin":
			if result.ok:
				centered("Calibration terminée", size.y * .36, 52, GOOD)
				var y := size.y * .46
				for k in result.result:
					var r: Dictionary = result.result[k]
					centered("%s : erreur attendue %.1f cm, %d tirs, %d écartés" % [k.capitalize(), r.error_cm, r.shots, r.rejected], y, 32)
					y += 48
			else:
				centered("Pas assez de tirs valides, recommencez", size.y * .45, 44, BAD)
			centered("Échap : menu", size.y * .7, 28, MUTED)
