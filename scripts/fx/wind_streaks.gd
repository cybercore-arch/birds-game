class_name WindStreaks
extends MeshInstance3D
## Линии ветра: неподвижные в мире штрихи вокруг птицы, вытянутые вдоль скорости.
## Птица пролетает мимо них, и глаз читает это как скорость.

const COUNT := 70
const RADIUS := 16.0

var target: Bird
var _points: Array[Vector3] = []
var _mesh := ImmediateMesh.new()
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	top_level = true
	mesh = _mesh
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.no_depth_test = false
	material_override = material
	extra_cull_margin = 1000.0
	_rng.seed = 7
	for i in COUNT:
		_points.append(Vector3.INF)


func _process(_delta: float) -> void:
	_mesh.clear_surfaces()
	if target == null or target.data == null or target.mode == Bird.Mode.GROUND:
		return
	var v := target.velocity
	var speed := v.length()
	var vg := target.data.cruise_speed
	var strength := clampf((speed / vg - 0.55) / 0.9, 0.0, 1.0)
	if strength <= 0.01:
		return
	var vdir := v / speed
	var origin := target.global_position
	var side := vdir.cross(Vector3.UP)
	if side.length() < 0.1:
		side = Vector3.RIGHT
	side = side.normalized()
	var up := side.cross(vdir)
	var length := clampf(speed * 0.06, 0.6, 3.5)
	var inner := 1.2 + target.data.size * target.data.wing_span * 0.9

	_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in COUNT:
		var p := _points[i]
		var rel := p - origin
		if p == Vector3.INF or rel.length() > RADIUS * 1.2 or rel.dot(vdir) < -RADIUS * 0.4:
			# новый штрих появляется впереди, вне модели птицы
			var r := _rng.randf_range(inner, RADIUS * 0.75)
			var a := _rng.randf() * TAU
			p = origin + vdir * _rng.randf_range(RADIUS * 0.3, RADIUS) + side * cos(a) * r + up * sin(a) * r
			_points[i] = p
			rel = p - origin
		# штрихи растворяются на краях
		var fade := 1.0 - clampf(rel.length() / (RADIUS * 1.2), 0.0, 1.0)
		var alpha := fade * strength * 0.55
		var c := Color(1.0, 1.0, 1.0, alpha)
		_mesh.surface_set_color(c)
		_mesh.surface_add_vertex(p)
		_mesh.surface_set_color(Color(1.0, 1.0, 1.0, 0.0))
		_mesh.surface_add_vertex(p - vdir * length)
	_mesh.surface_end()
	global_transform = Transform3D.IDENTITY
