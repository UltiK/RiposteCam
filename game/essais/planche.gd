extends Node3D
## Planche d'images d'un geste, pour juger un mouvement sans temps réel. Le temps est simulé pas à pas (60 images/s).
## godot --path game res://essais/planche.tscn -- sortie.png ["perso:objet:hésite:début:pas:impacts:vue[:distance[:graine]]"...]
## Une ligne par description : 7 images à partir de « début » (s après le début du geste), une toutes les « pas » s.
## impacts : zone@instant séparés par « + », par exemple thorax@0.9+jambe-d@1.4 (voir AIM ; -g ou -d pour le côté, à droite sinon).
## « stop » devant une zone : cet impact suffit à l'arrêter. « =avant » impose la façon de tomber. vue : 0 de face, 1 de profil.

const W := 274
const H := 300
const SHOTS := 7
const DT := 1.0 / 60.0
## Endroits visés : un os et un écart vers le côté choisi, le haut, l'avant ; ou le milieu de deux os.
const AIM := {"tête": ["Head", Vector3(.02, .09, 0)], "thorax": ["Spine2", Vector3(.08, .03, 0)], "ventre": ["Spine1", Vector3(.05, -.06, 0)],
	"bassin": ["Pelvis", Vector3(.08, .02, 0)], "cuisse": ["Thigh", "Calf"], "jambe": ["Calf", "Foot"], "main": ["Hand", Vector3.ZERO],
	"avant-bras": ["Forearm", "Hand"], "bras": ["UpperArm", "Forearm"]}

func _shoot(p: Personnage, spec: String) -> void:
	if spec.begins_with("="):
		p.fall(Tracker.now(), spec.substr(1))
		return
	if spec.begins_with("stop"):
		p.resist = 0
		spec = spec.substr(4)
	var name := spec.trim_suffix("-g").trim_suffix("-d")
	var side := 1.0 if spec.ends_with("-g") else -1.0
	var a: Array = AIM[name]
	var place := p.skel.global_transform
	var bone := func(b: String) -> Vector3: return p.gestes.at[b if p.gestes.at.has(b) else ("L" if side > 0 else "R") + b].origin
	var at: Vector3 = bone.call(a[0])
	at = place * (at.lerp(bone.call(a[1]), .5) if a[1] is String else at + a[1] * Vector3(side, 1, 1))
	var from := Vector3(0, 1.6, 0)
	if name in ["main", "avant-bras", "bras"]:      # de côté, pour ne toucher que le bras
		from = at + place.basis * (Vector3(side * 4.0, .5, .8) if name != "bras" else Vector3(-side * .6, 4.0, .5))
	var h := p.hit(from, (at - from).normalized(), Tracker.now())
	if h.is_empty():
		print("manqué : ", spec)
		return
	var stopped := p.hurt(h, Tracker.now())
	p.mark(h)
	print("%s : zone %s, côté %d, %s%s" % [spec, h.zone, h.side, p.how if stopped else "continue", ", " + p._way if p.down() else ""])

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
	cam.fov = 17
	var rows := a.slice(1)
	var out := Image.create(W * SHOTS, H * rows.size(), false, Image.FORMAT_RGB8)
	for r in rows.size():
		var f: PackedStringArray = rows[r].split(":")
		var p := Personnage.new()
		add_child(p)
		p.setup(f[0])
		var rng := RandomNumberGenerator.new()
		rng.seed = int(f[8]) if f.size() > 8 else 5
		p.position.z = -float(f[7]) if f.size() > 7 else -12.0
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
		while k < SHOTS:
			Tracker.simulated += DT
			t += DT
			for h in hits.duplicate():
				if t >= h[1]:
					hits.erase(h)
					_shoot(p, h[0])
			p._process(DT)
			p.anim.advance(DT)
			var shoot: bool = t >= float(f[3]) + k * float(f[4])
			if shoot:
				var focus := p.skel.global_transform * (p.gestes.at.Pelvis.origin as Vector3) if not p.gestes.at.is_empty() else p.position
				focus.y = .92
				var side := f.size() > 6 and f[6] == "1"
				cam.position = focus + (Vector3(-3.7, .7, 7.0) if side else Vector3(0, .7, 8))
				cam.position.x = clampf(cam.position.x, -3.8, 3.8)
				cam.look_at(focus)
			RenderingServer.render_loop_enabled = shoot      # seules les images gardées sont dessinées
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
