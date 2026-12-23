extends Node3D
## Vue d'un lieu avec des personnages, pour juger décor, lumières et ombres.
## godot --path game res://essais/lieu.tscn -- sortie.png lieu [champ=30] [torche=x,y] [perso:objet:x:z[:cap]]...
## x,y : point visé à l'écran (0..1) ; objet : arme, telephone, couteau, mains ou rien ; cap en degrés, 0 = face au tireur.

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
	for s in a.slice(2):
		if s.begins_with("champ="):
			fov = float(s.get_slice("=", 1))
		elif s.begins_with("torche="):
			beam = Vector2(float(s.get_slice("=", 1).get_slice(",", 0)), float(s.get_slice(",", 1)))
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
