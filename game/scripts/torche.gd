class_name Torche
extends Node3D
## Lampe torche fixée sous le canon : elle éclaire là où l'arme vise. Faisceau serré et halo large. Partie presque de l'œil,
## elle ne ferait sur les personnages que des ombres cachées derrière eux : on les évite, elles brûlaient les vêtements clairs.

const COLOR := Color(1.0, .97, .90)
const CONE := [[6.0, 10.0, 0.9], [0.5, 36.0, 0.8]]      # énergie, demi-angle, adoucissement du bord
const DECAY := 1.0
const FOCUS := 7.0         # m, distance où le faisceau croise la ligne de visée
var lit := false
var _spots: Array[SpotLight3D] = []

func _init() -> void:
	for c in CONE:
		var s := SpotLight3D.new()
		s.light_color = COLOR
		s.light_energy = c[0]
		s.spot_angle = c[1]
		s.spot_angle_attenuation = c[2]
		s.spot_attenuation = DECAY
		s.light_specular = .4
		s.spot_range = 60.0
		add_child(s)
		_spots.append(s)
	visible = false

## eye : œil du tireur ; dir : direction visée.
func aim(eye: Vector3, dir: Vector3) -> void:
	var from := eye + dir * .45 + Vector3(.10, -.17, 0)
	look_at_from_position(from, eye + dir * FOCUS)
	visible = true
	lit = true

func off() -> void:
	visible = false
	lit = false
