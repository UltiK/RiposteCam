class_name Plaque
extends StyleBox
## Panneau en relief : dégradé du haut vers le bas, liseré éclairé par-dessus, ombre ou halo autour. Sert aux boutons, aux listes et aux cadres.

var top := Color("2b3541")
var bottom := Color("1b222b")
var light := Color(1, 1, 1, .20)      # liseré en haut
var dark := Color(1, 1, 1, .05)       # et en bas
var edge := 1.5
var radius := 14.0
var halo := 14                        # largeur de l'ombre
var shade := Color(0, 0, 0, .38)
var spread := 0.0                     # déborde d'autant
var drop := 5.0                       # l'ombre tombe d'autant

static func of(values: Dictionary, side := 14.0, over := 10.0) -> Plaque:
	var p := Plaque.new()
	for k in values:
		p.set(k, values[k])
	p.content_margin_left = side
	p.content_margin_right = side
	p.content_margin_top = over
	p.content_margin_bottom = over
	return p

func _draw(rid: RID, r: Rect2) -> void:
	r = r.grow(spread)
	var rad := minf(radius, minf(r.size.x, r.size.y) / 2)
	if halo > 0:
		var s := StyleBoxFlat.new()
		s.bg_color = shade
		s.set_corner_radius_all(int(rad))
		s.shadow_size = halo
		s.shadow_color = shade
		s.draw(rid, Rect2(r.position + Vector2(0, drop), r.size))
	var pts := PackedVector2Array()
	for corner in [[r.position + Vector2(rad, rad), PI], [Vector2(r.end.x - rad, r.position.y + rad), 1.5 * PI], [r.end - Vector2(rad, rad), 0.0],
			[Vector2(r.position.x + rad, r.end.y - rad), .5 * PI]]:
		for i in 9:
			pts.append(corner[0] + Vector2.from_angle(corner[1] + i * PI / 16) * rad)
	var fill := PackedColorArray()
	var line := PackedColorArray()
	for p in pts:
		var y := (p.y - r.position.y) / r.size.y
		fill.append(top.lerp(bottom, y))
		line.append(light.lerp(dark, sqrt(clampf(y, 0, 1))))
	RenderingServer.canvas_item_add_polygon(rid, pts, fill)
	if edge > 0.0:
		pts.append(pts[0])
		line.append(line[0])
		RenderingServer.canvas_item_add_polyline(rid, pts, line, edge, true)
