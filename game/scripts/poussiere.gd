class_name Poussiere
extends MultiMeshInstance3D
## Poussière en suspension : elle ne se voit que dans le faisceau de la torche, l'éclair d'un tir ou un rayon de soleil.

const COUNT := 420
const ROOM := Vector3(7.0, 3.2, 9.0)      # m ; le volume qu'elle occupe devant le tireur
var _mat := ShaderMaterial.new()

func _init(place: Dictionary) -> void:
	_mat.shader = load("res://scripts/poussiere.gdshader")
	_mat.set_shader_parameter("room", ROOM)
	_mat.set_shader_parameter("sun", place.get("motes", 0.0))
	if place.lamps:
		_mat.set_shader_parameter("sun_dir", (place.lamps[0].at as Vector3).normalized())
	var cones := PackedVector4Array()
	for c in Torche.CONE:
		cones.append(Vector4(c[0], cos(deg_to_rad(c[1])), c[2], Torche.DECAY))
	_mat.set_shader_parameter("torch_cone", cones)
	flash(PackedVector4Array([Vector4.ZERO, Vector4.ZERO]))
	var rng := RandomNumberGenerator.new()      # tirage à part, pour ne rien changer aux exercices rejoués avec une graine
	rng.seed = 5
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = QuadMesh.new()
	mm.instance_count = COUNT
	for i in COUNT:
		mm.set_instance_transform(i, Transform3D())
		mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
	multimesh = mm
	material_override = _mat
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -50, Vector3.ONE * 100)

func light_up(torch: Torche) -> void:
	var at := torch.global_position
	_mat.set_shader_parameter("torch_at", Vector4(at.x, at.y, at.z, float(torch.lit)))
	_mat.set_shader_parameter("torch_dir", -torch.global_basis.z)

func flash(f: PackedVector4Array) -> void:
	_mat.set_shader_parameter("flash", f)
