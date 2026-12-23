extends Control
## Enchaîne les écrans. Échap revient au menu.

const SCREENS := {
	"menu": preload("res://scripts/menu.gd"),
	"calibration": preload("res://scripts/calibration.gd"),
	"precision": preload("res://scripts/precision.gd"),
	"decision": preload("res://scripts/decision.gd"),
	"assaut": preload("res://scripts/assaut.gd"),
	"vue2d": preload("res://scripts/vue2d.gd"),
	"debrief": preload("res://scripts/debrief.gd"),
}
var current: Control

func _ready() -> void:
	var first := "menu"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--ecran="):
			first = a.get_slice("=", 1)
		elif a.begins_with("--capture="):
			_capture(a.get_slice("=", 1))
	go(first)

func go(screen: String, args := {}) -> void:
	if current:
		current.queue_free()
	current = SCREENS[screen].new()
	current.set_anchors_preset(PRESET_FULL_RECT)
	current.set_meta("args", args)
	current.connect("goto", go)
	add_child(current)

func _input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		if current is Menu_:
			get_tree().quit()
		else:
			Tracker.send({"cmd": "calib_cancel"})
			go("menu")

# Essais automatiques : --capture=fichier.png:secondes
func _capture(arg: String) -> void:
	await get_tree().create_timer(float(arg.get_slice(":", 1))).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(arg.get_slice(":", 0))
	get_tree().quit()
