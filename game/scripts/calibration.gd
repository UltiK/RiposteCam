extends ScreenBase
## 1. apprentissage du son du tir ; 2. neuf cibles à viser et tirer ; 3. six autres, penché : l'arme s'incline et se décale, ce que
## des tirs droits ne permettent pas de régler.

const GRID := [Vector2(.5, .5), Vector2(.12, .14), Vector2(.88, .14), Vector2(.88, .86), Vector2(.12, .86),
	Vector2(.5, .14), Vector2(.88, .5), Vector2(.5, .86), Vector2(.12, .5),
	Vector2(.5, .5), Vector2(.88, .14), Vector2(.12, .86), Vector2(.5, .5), Vector2(.12, .14), Vector2(.88, .86)]
const UPRIGHT := 9            # premières cibles, tirées droit ; puis LEANT à gauche et autant à droite
const LEANT := 3
const POOR := 4.0             # cm, erreur au-delà de laquelle un tir au moins a été mal visé
var step := "son"
var learned := 0
var total := 5
var index := 0
var result := {}
var warning := ""
var refused := ""             # dernier bruit écarté, montré un instant
var refused_at := -10.0
var started := false

func _ready() -> void:
	Tracker.message.connect(_on_message)

func _process(d: float) -> void:
	super(d)
	if Tracker.connected and not started:
		started = true
		Tracker.send({"cmd": "learn"})

## De quel côté se pencher : -1 à gauche, 1 à droite, 0 droit.
func _side() -> int:
	return 0 if index < UPRIGHT else (-1 if index < UPRIGHT + LEANT else 1)

func _next_target() -> void:
	Tracker.send({"cmd": "calib_target", "x": GRID[index].x, "y": GRID[index].y, "side": _side()})

func _on_message(m: Dictionary) -> void:
	match m.get("type", ""):
		"learn":
			learned = int(m.count)
			total = int(m.total)
		"learn_done":
			step = "cibles"
			Tracker.send({"cmd": "calib_start"})
			_next_target()
		"noise":
			refused = "Bruit écarté : %s (%+d dB par rapport à vos tirs)" % [m.why, m.gap]
			refused_at = Tracker.now()
		"calib_shot":
			if step != "cibles":
				return
			if not m.valid:
				warning = "Penchez-vous davantage, puis recommencez cette cible" if m.get("straight", false) \
						else "Arme non vue au moment du tir : recommencez cette cible"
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
		centered("Quittez le jeu, puis double-cliquez sur « RiposteCam.command »", size.y * .52, 30, MUTED)
		return
	match step:
		"son":
			centered("Apprentissage du son", size.y * .38, 52)
			centered("Face à l'écran, tirez %d fois à sec, au calme" % total, size.y * .46, 32, MUTED)
			centered("%d / %d" % [learned, total], size.y * .58, 80, ACCENT)
			_weapon()
			_microphone()
		"cibles":
			var side := _side()
			if side:
				centered("Penchez-vous à %s, comme derrière un abri" % ("gauche" if side < 0 else "droite"), size.y * .26, 44, ACCENT)
				_arrow(side)
			centered("Visez le centre de la cible et tirez  (%d / %d)" % [index + 1, GRID.size()], size.y * .32, 32, MUTED)
			var c := to_px(GRID[index])
			for r in [60, 38, 16]:
				draw_arc(c, r, 0, TAU, 64, INK, 2.5, true)
			draw_circle(c, 6, BAD)
			if warning:
				centered(warning, size.y * .40, 28, BAD)
			elif Tracker.now() - refused_at < 2.5:
				centered(refused, size.y * .40, 28, ACCENT)
			_weapon()
		"calcul":
			centered("Calcul en cours", size.y * .5, 44)
		"fin":
			if result.ok:
				var poor: bool = result.result.values().all(func(r): return r.error_cm > POOR)
				centered("Calibration imprécise" if poor else "Calibration terminée", size.y * .36, 52, BAD if poor else GOOD)
				if poor:
					centered("Refaites-la en visant bien le centre de chaque cible", size.y * .62, 32)
				var y := size.y * .46
				for k in result.result:
					var r: Dictionary = result.result[k]
					centered("%s : erreur attendue %s cm, %d tirs, %d écartés" % [k.capitalize(), num(r.error_cm, 1), r.shots, r.rejected], y, 32)
					y += 48
			else:
				centered("Pas assez de tirs valides, recommencez", size.y * .45, 44, BAD)
			centered("Échap : menu", size.y * .7, 28, MUTED)

func _arrow(side: int) -> void:
	var tip := Vector2(size.x * (.5 + .34 * side), size.y * .245)
	draw_line(tip - Vector2(110 * side, 0), tip, ACCENT, 8, true)
	draw_polyline(PackedVector2Array([tip + Vector2(-30 * side, -30), tip, tip + Vector2(-30 * side, 30)]), ACCENT, 8, true)

## Sans l'arme à l'image, aucun tir ne compte.
func _weapon() -> void:
	var seen := Tracker.valid
	centered("Arme vue par la caméra" if seen else "Arme non vue : tournez les deux marqueurs vers la caméra", size.y * .68, 28, GOOD if seen else BAD)

func _microphone() -> void:
	var st: Dictionary = Tracker.status
	var mic: String = st.get("mic", "")
	if st.is_empty():
		return
	if mic == "":
		centered("Micro indisponible : regardez le message du Terminal", size.y * .75, 28, BAD)
	elif st.get("wireless", false):
		centered("Micro sans fil : %s" % mic, size.y * .75, 28, BAD)
		centered("Choisissez celui de l'ordinateur dans les réglages du son, puis relancez RiposteCam", size.y * .79, 26, MUTED)
	else:
		centered("Micro : %s" % mic, size.y * .75, 26, MUTED)
