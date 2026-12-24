extends Control
## Enchaîne les écrans. Échap revient au menu, dans l'onglet d'où l'on vient. Pendant un exercice, L allume ou éteint le laser, B la fenêtre de débogage.

const SCREENS := {
	"menu": preload("res://scripts/menu.gd"),
	"calibration": preload("res://scripts/calibration.gd"),
	"preparation": preload("res://scripts/preparation.gd"),
	"chrono": preload("res://scripts/chrono.gd"),
	"precision": preload("res://scripts/precision.gd"),
	"decision": preload("res://scripts/decision.gd"),
	"assaut": preload("res://scripts/assaut.gd"),
	"immersion": preload("res://scripts/immersion.gd"),
	"survie": preload("res://scripts/survie.gd"),
	"abri": preload("res://scripts/abri.gd"),
	"hall": preload("res://scripts/hall.gd"),
	"vue2d": preload("res://scripts/vue2d.gd"),
	"debrief": preload("res://scripts/debrief.gd"),
}
const EXERCISES := ["chrono", "precision", "decision", "assaut", "immersion", "survie", "abri", "hall"]
const TABS := {"calibration": {"tab": "calibration"}, "vue2d": {"tab": "calibration"}}      # onglet du menu où ramène chaque écran, sinon le premier
var current: Control
var shown := ""
var laser := Laser.new()
var debogage := Debogage.new()
var depart := Depart.new()

func _ready() -> void:
	for overlay: Control in [depart, debogage, laser]:
		overlay.set_anchors_preset(PRESET_FULL_RECT)
		add_child(overlay)
	Session.show_on_monitor()
	var first := "menu"
	var args := {}
	for a in OS.get_cmdline_user_args():
		var value := a.get_slice("=", 1)
		match a.get_slice("=", 0):
			"--ecran": first = value
			"--exercice": args.exercise = value
			"--onglet": args.tab = value
			"--debogage": debogage.open = value == "oui"
			"--lieu": Session.place = value
			"--niveau": Session.level = value
			"--seance": Session.last = JSON.parse_string(FileAccess.get_file_as_string(value))
			"--capture": _capture(value)
	go(first, args)

func go(screen: String, args := {}) -> void:
	if screen == "menu" and args.is_empty():
		args = TABS.get(shown, {})
	shown = screen
	if current:
		current.queue_free()
	current = SCREENS[screen].new()
	current.set_anchors_preset(PRESET_FULL_RECT)
	current.set_meta("args", args)
	current.connect("goto", go)
	laser.start(screen in EXERCISES)
	debogage.start(screen in EXERCISES, current)
	depart.start(current.place if current is Stand3D else screen, screen in EXERCISES)
	Sons.live = screen in EXERCISES
	if not Sons.live:
		Ambiance.stop()
	add_child(current)

func _input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_L and laser.active:
		laser.toggle()
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_B and debogage.active:
		debogage.toggle()
	if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		if current is Menu_:
			get_tree().quit()
		else:
			Tracker.send({"cmd": "calib_cancel"})
			go("menu")

# Essais : --ecran=preparation --exercice=assaut, --ecran=debrief --seance=fichier.json, --capture=fichier.png:secondes
func _capture(arg: String) -> void:
	await get_tree().create_timer(float(arg.get_slice(":", 1))).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(arg.get_slice(":", 0))
	get_tree().quit()
