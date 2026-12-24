extends Node3D
## Vue d'un lieu avec des personnages, pour juger décor, lumières et ombres.
## godot --path game res://essais/lieu.tscn -- sortie.png lieu [champ=30] [torche=x,y] [pulse=0..1] [foule=graine:secondes[:âge]] [perso:objet:x:z[:cap]]...
## x,y : point visé à l'écran (0..1) ; objet : arme, telephone, couteau, mains ou rien ; cap en degrés, 0 = face au tireur.
## foule : les passants du lieu après tant de secondes, un coup de feu étant parti « âge » secondes plus tôt.

func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	Session.volume = 0.0
	var fov := 30.0
	var torch := Torche.new()
	add_child(torch)
	var d := Decor.create(a[1])
	add_child(d)
	d.build(10.0, 5.0)
	var cam := Camera3D.new()
	add_child(cam)
	cam.position = d.eye
	var beam := Vector2.INF
	var people := []
	var crowd := PackedFloat64Array()
	for s in a.slice(2):
		if s.begins_with("champ="):
			fov = float(s.get_slice("=", 1))
		elif s.begins_with("torche="):
			beam = Vector2(float(s.get_slice("=", 1).get_slice(",", 0)), float(s.get_slice(",", 1)))
		elif s.begins_with("pulse="):
			d.pulse(float(s.get_slice("=", 1)))
		elif s.begins_with("foule="):
			crowd = s.get_slice("=", 1).split_floats(":")
		else:
			var f := s.split(":")
			var p := Personnage.new()
			add_child(p)
			p.setup(f[0])
			var rng := RandomNumberGenerator.new()
			rng.seed = people.size()
			p.position = Vector3(float(f[2]), 0, -float(f[3]))
			p.rotation.y = atan2(-p.position.x, -p.position.z) + deg_to_rad(float(f[4]) if f.size() > 4 else 0.0)
			p.begin(f[1] if f[1] != "rien" else "mains", false, rng)
			if f[1] != "rien":
				p.act_at = Tracker.now() - 3.0
				p.pause = 0.0
			people.append(p)
			print(s, "  place libre : ", d.is_free(p.position))
	cam.fov = fov
	cam.make_current()
	if crowd:
		var size := get_viewport().get_visible_rect().size
		people += await _live(Passants.new(d, tan(deg_to_rad(fov / 2)) * size.x / size.y, int(crowd[0])), crowd)
	for i in 4:
		await get_tree().process_frame
	if beam != Vector2.INF:
		var size := get_viewport().get_visible_rect().size
		torch.aim(d.eye, cam.project_ray_normal(beam * size))
	d.light_up(torch)
	d.shade(people)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(a[0])
	get_tree().quit()

## Fait vivre les passants image par image, horloge imposée.
func _live(crowd: Passants, f: PackedFloat64Array) -> Array:
	add_child(crowd)
	for p in crowd.get_children():
		p.set_process(false)
	Tracker.simulated = Tracker.now()
	crowd.stage(5.5)
	RenderingServer.render_loop_enabled = false
	for i in int(f[1] * 60):
		Tracker.simulated += 1.0 / 60
		if f.size() > 2 and i == int((f[1] - f[2]) * 60):
			crowd.alarm()
		for p in crowd.present():
			p._process(1.0 / 60)
		await get_tree().process_frame
	RenderingServer.render_loop_enabled = true
	return crowd.present()
