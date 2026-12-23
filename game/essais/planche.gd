extends Node3D
## Planche d'images d'un geste, pour juger un mouvement sans temps réel. Le temps est simulé pas à pas (60 images/s).
## godot --path game res://essais/planche.tscn -- sortie.png ["perso:objet:hésite:début:pas:impacts:côté"...]
## Une ligne par description : 8 images à partir de « début » (s après le début du geste), une toutes les « pas » s.
## impacts : zone@instant séparés par « + », par exemple torse@0.9+tête@1.4 ; côté = 1 pour une vue de profil.

const W := 240
const H := 330
const DT := 1.0 / 60.0

func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	Session.volume = 0.0
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2i(W, H)
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	var d := SousSol.new()
	add_child(d)
	d.build(18.0, 2.4)
	var cam := Camera3D.new()
	add_child(cam)
	cam.make_current()
	var rows := a.slice(1)
	var out := Image.create(W * 8, H * rows.size(), false, Image.FORMAT_RGB8)
	for r in rows.size():
		var f: PackedStringArray = rows[r].split(":")
		var p := Personnage.new()
		add_child(p)
		p.setup(f[0])
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		p.position.z = -12.0
		p.begin(f[1], f[2] == "1", rng)
		p.speed = 1.0
		p.pause = 0.8 if f[2] == "1" else 0.0
		p.resist = 99
		p.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		p.set_process(false)
		var hits := []
		if f.size() > 5 and f[5] != "":
			for x in f[5].split("+"):
				hits.append([x.get_slice("@", 0), float(x.get_slice("@", 1))])
		var t := -0.1
		var k := 0
		Tracker.simulated = 1000.0
		p.act_at = 1000.1
		while k < 8:
			Tracker.simulated += DT
			t += DT
			for h in hits.duplicate():
				if t >= h[1]:
					hits.erase(h)
					if h[0] == "stop":
						p.resist = 1
						h[0] = "torse"
					p.hurt({"zone": h[0], "side": 1.0}, Tracker.now())
			p._process(DT)
			p.anim.advance(DT)
			var shoot: bool = t >= float(f[3]) + k * float(f[4])
			if shoot:
				var side := f.size() > 6 and f[6] == "1"
				var focus := p.position + Vector3(0, .95, 0)
				cam.position = focus + (Vector3(-7.5, .3, 2.0) if side else Vector3(0, .5, 8))
				cam.position.x = clampf(cam.position.x, -3.8, 3.8)
				cam.look_at(focus)
				cam.fov = 34 if side else 17
			await get_tree().process_frame
			if shoot:
				await RenderingServer.frame_post_draw
				var img := get_viewport().get_texture().get_image()
				img.convert(Image.FORMAT_RGB8)
				out.blit_rect(img, Rect2i(0, 0, W, H), Vector2i(W * k, H * r))
				k += 1
		p.free()
	out.save_png(a[0])
	get_tree().quit()
