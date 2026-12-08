class_name World
extends Node3D
## Процедурная карта: холмистый рельеф, лес, россыпь камней и скал,
## в центре большая двойная скала-арка. Всё строится из кода,
## поэтому карту легко менять через параметры и seed.

@export var world_seed := 1337
@export var map_size := 600.0
@export var cells := 150
@export var tree_count := 420
@export var small_rock_count := 900
@export var big_rock_count := 70

const CLEAR_RADIUS := 45.0     ## ровная площадка вокруг арки
const SPAWN_Z := 70.0

var _noise := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _forest := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()

var _rock_material := StandardMaterial3D.new()
var _prop_material := StandardMaterial3D.new()

## Восходящие потоки: x, z центра, радиус, сила (м/с^2). Заполняется в _build_thermals().
var thermals: Array[Vector4] = []
const THERMAL_TOP := 130.0


func _ready() -> void:
	_noise.seed = world_seed
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.006
	_noise.fractal_octaves = 3
	_detail.seed = world_seed + 1
	_detail.frequency = 0.04
	_forest.seed = world_seed + 2
	_forest.frequency = 0.012
	_rng.seed = world_seed

	_rock_material.albedo_color = Color(0.5, 0.46, 0.41)
	_rock_material.roughness = 1.0
	_prop_material.vertex_color_use_as_albedo = true
	_prop_material.roughness = 1.0

	_build_environment()
	_build_terrain()
	_build_arch()
	_build_rocks()
	_build_trees()
	_build_thermals()


func height_at(x: float, z: float) -> float:
	var d := Vector2(x, z).length()
	var h := _noise.get_noise_2d(x, z) * 22.0 + _detail.get_noise_2d(x, z) * 2.5
	h *= smoothstep(CLEAR_RADIUS, CLEAR_RADIUS + 70.0, d)
	# гряда по краям карты, чтобы птицы не улетали в пустоту
	var edge := maxf(absf(x), absf(z))
	var rim := clampf((edge - map_size * 0.38) / (map_size * 0.12), 0.0, 1.0)
	return h + rim * rim * 45.0


func spawn_position() -> Vector3:
	return Vector3(0.0, height_at(0.0, SPAWN_Z) + 0.6, SPAWN_Z)


# --- небо и свет -----------------------------------------------------------------

func _build_environment() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.25, 0.5, 0.85)
	sky_material.sky_horizon_color = Color(0.72, 0.82, 0.92)
	sky_material.ground_horizon_color = Color(0.72, 0.82, 0.92)
	sky_material.ground_bottom_color = Color(0.35, 0.4, 0.35)
	var sky := Sky.new()
	sky.sky_material = sky_material

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.72, 0.82, 0.92)
	env.fog_density = 0.0012

	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, 35.0, 0.0)
	sun.shadow_enabled = true
	sun.light_energy = 0.9
	sun.directional_shadow_max_distance = 300.0
	add_child(sun)


# --- рельеф --------------------------------------------------------------------------

func _build_terrain() -> void:
	var step := map_size / cells
	var half := map_size * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in cells:
		for ix in cells:
			var x0 := -half + ix * step
			var z0 := -half + iz * step
			var p00 := Vector3(x0, height_at(x0, z0), z0)
			var p10 := Vector3(x0 + step, height_at(x0 + step, z0), z0)
			var p01 := Vector3(x0, height_at(x0, z0 + step), z0 + step)
			var p11 := Vector3(x0 + step, height_at(x0 + step, z0 + step), z0 + step)
			_add_triangle(st, p00, p10, p11)
			_add_triangle(st, p00, p11, p01)
	var mesh := st.commit()

	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 1.0
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	add_child(instance)

	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := mesh.create_trimesh_shape()
	shape.backface_collision = true
	collision.shape = shape
	body.add_child(collision)
	add_child(body)


func _add_triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var normal := (c - a).cross(b - a).normalized()
	var center := (a + b + c) / 3.0
	var color := _terrain_color(normal, center)
	st.set_normal(normal)
	st.set_color(color)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


func _terrain_color(normal: Vector3, pos: Vector3) -> Color:
	var slope := 1.0 - normal.y
	var variation := _detail.get_noise_2d(pos.x * 3.0, pos.z * 3.0) * 0.5 + 0.5
	if slope > 0.3:
		var rock := Color(0.46, 0.43, 0.4).lerp(Color(0.34, 0.32, 0.3), variation)
		return rock
	if pos.y < -9.0:
		return Color(0.45, 0.38, 0.25).lerp(Color(0.38, 0.33, 0.22), variation)
	var grass := Color(0.22, 0.42, 0.14).lerp(Color(0.36, 0.55, 0.2), variation)
	if pos.y > 22.0:
		grass = grass.lerp(Color(0.62, 0.64, 0.6), clampf((pos.y - 22.0) / 12.0, 0.0, 1.0))
	return grass


# --- центральная арка ---------------------------------------------------------------

func _build_arch() -> void:
	var arch := CSGCombiner3D.new()
	arch.name = "Arch"
	arch.use_collision = true
	# две высокие скалы и перемычка сверху: между ними остаётся вертикальный проём
	_add_ellipsoid(arch, Vector3(-14.0, 30.0, 0.0), Vector3(11.0, 38.0, 11.0))
	_add_ellipsoid(arch, Vector3(14.0, 26.0, 2.0), Vector3(10.0, 34.0, 10.0))
	_add_ellipsoid(arch, Vector3(0.0, 52.0, 1.0), Vector3(22.0, 7.0, 8.0))
	# валуны у подножия
	for i in 10:
		var angle := _rng.randf() * TAU
		var radius := _rng.randf_range(14.0, 24.0)
		var size := _rng.randf_range(3.0, 7.0)
		_add_ellipsoid(arch, Vector3(cos(angle) * radius, size * 0.4, sin(angle) * radius), Vector3(size, size * 0.8, size))
	add_child(arch)


func _add_ellipsoid(parent: CSGCombiner3D, pos: Vector3, radii: Vector3) -> void:
	var sphere := CSGSphere3D.new()
	sphere.radius = 1.0
	sphere.radial_segments = 9
	sphere.rings = 6
	sphere.smooth_faces = false
	sphere.material = _rock_material
	sphere.position = pos
	sphere.scale = radii
	parent.add_child(sphere)


# --- камни и скалы -------------------------------------------------------------------

func _build_rocks() -> void:
	var half := map_size * 0.46

	# мелкие камни: 4 варианта формы, каждый рисуется одним MultiMesh (декор, без коллизии)
	var variants := 4
	for v in variants:
		var rock := _make_rock(world_seed + 100 + v, 1.0, Vector3(1.0, 0.65 + 0.1 * v, 1.0), Color.WHITE)
		var transforms: Array[Transform3D] = []
		var colors: Array[Color] = []
		for i in small_rock_count / variants:
			var pos := _random_ground_position(half)
			if pos == Vector3.INF:
				continue
			var s := _rng.randf_range(0.25, 1.3)
			var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s))
			transforms.append(Transform3D(basis, pos + Vector3.DOWN * 0.15 * s))
			var shade := _rng.randf_range(0.7, 1.15)
			colors.append(Color(0.5, 0.47, 0.42) * shade)
		_add_multimesh(rock["mesh"], transforms, colors)

	# крупные скалы: у каждой своя форма и коллизия
	for i in big_rock_count:
		var near_arch := i < 14
		var pos := Vector3.INF
		if near_arch:
			var angle := _rng.randf() * TAU
			var dist := _rng.randf_range(32.0, 75.0)
			pos = Vector3(cos(angle) * dist, 0.0, sin(angle) * dist)
			pos.y = height_at(pos.x, pos.z)
		else:
			pos = _random_ground_position(half)
		if pos == Vector3.INF:
			continue
		var radius := _rng.randf_range(2.5, 9.0)
		var squash := Vector3(_rng.randf_range(0.8, 1.4), _rng.randf_range(0.7, 1.6), _rng.randf_range(0.8, 1.4))
		var shade := _rng.randf_range(0.75, 1.1)
		var rock := _make_rock(_rng.randi(), radius, squash, Color(0.5, 0.46, 0.41) * shade)
		var body := StaticBody3D.new()
		body.position = pos + Vector3.DOWN * radius * 0.25
		body.rotation.y = _rng.randf() * TAU
		var instance := MeshInstance3D.new()
		instance.mesh = rock["mesh"]
		instance.material_override = _prop_material
		body.add_child(instance)
		var collision := CollisionShape3D.new()
		var shape := ConvexPolygonShape3D.new()
		shape.points = rock["points"]
		collision.shape = shape
		body.add_child(collision)
		add_child(body)


## Низкополигональный камень: шар со смещёнными вершинами и плоскими гранями.
func _make_rock(seed_value: int, radius: float, squash: Vector3, color: Color) -> Dictionary:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 7
	sphere.rings = 4
	var arrays := sphere.get_mesh_arrays()
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]

	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 1.2
	var moved := PackedVector3Array()
	moved.resize(verts.size())
	for i in verts.size():
		var d := verts[i].normalized()
		var r := radius * (1.0 + 0.35 * noise.get_noise_3dv(d * 2.0))
		moved[i] = Vector3(d.x * squash.x, d.y * squash.y, d.z * squash.z) * r

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(color)
	for i in range(0, indices.size(), 3):
		for k in 3:
			st.set_smooth_group(-1)
			st.add_vertex(moved[indices[i + k]])
	st.generate_normals()
	return {"mesh": st.commit(), "points": moved}


# --- лес --------------------------------------------------------------------------------

func _build_trees() -> void:
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.25
	trunk_mesh.bottom_radius = 0.4
	trunk_mesh.height = 4.0
	trunk_mesh.radial_segments = 5
	trunk_mesh.rings = 1
	var crown_a := CylinderMesh.new()
	crown_a.top_radius = 0.0
	crown_a.bottom_radius = 2.4
	crown_a.height = 6.0
	crown_a.radial_segments = 6
	crown_a.rings = 1
	var crown_b := CylinderMesh.new()
	crown_b.top_radius = 0.0
	crown_b.bottom_radius = 1.8
	crown_b.height = 5.0
	crown_b.radial_segments = 6
	crown_b.rings = 1

	var trunk_shape := CylinderShape3D.new()
	trunk_shape.radius = 0.4
	trunk_shape.height = 4.0
	var crown_shape := crown_a.create_convex_shape()

	var trunk_t: Array[Transform3D] = []
	var crown_a_t: Array[Transform3D] = []
	var crown_b_t: Array[Transform3D] = []
	var trunk_c: Array[Color] = []
	var crown_a_c: Array[Color] = []
	var crown_b_c: Array[Color] = []

	var half := map_size * 0.46
	var placed := 0
	var attempts := 0
	while placed < tree_count and attempts < tree_count * 12:
		attempts += 1
		var x := _rng.randf_range(-half, half)
		var z := _rng.randf_range(-half, half)
		if Vector2(x, z).length() < 40.0 or Vector2(x, z - SPAWN_Z).length() < 14.0:
			continue
		if _forest.get_noise_2d(x, z) < -0.05:
			continue
		var y := height_at(x, z)
		if y > 20.0 or absf(height_at(x + 2.0, z) - y) > 2.2 or absf(height_at(x, z + 2.0) - y) > 2.2:
			continue
		placed += 1
		var s := _rng.randf_range(0.8, 1.7)
		var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s))
		var base := Vector3(x, y - 0.2, z)
		trunk_t.append(Transform3D(basis, base + Vector3.UP * 2.0 * s))
		crown_a_t.append(Transform3D(basis, base + Vector3.UP * 6.0 * s))
		crown_b_t.append(Transform3D(basis, base + Vector3.UP * 8.5 * s))
		trunk_c.append(Color(0.33, 0.22, 0.12) * _rng.randf_range(0.8, 1.1))
		var green := Color(0.12, 0.34, 0.14).lerp(Color(0.2, 0.46, 0.18), _rng.randf())
		crown_a_c.append(green)
		crown_b_c.append(green.lightened(0.08))

		var body := StaticBody3D.new()
		body.position = base
		body.scale = Vector3.ONE * s
		var trunk_col := CollisionShape3D.new()
		trunk_col.shape = trunk_shape
		trunk_col.position = Vector3(0.0, 2.0, 0.0)
		body.add_child(trunk_col)
		var crown_col := CollisionShape3D.new()
		crown_col.shape = crown_shape
		crown_col.position = Vector3(0.0, 6.0, 0.0)
		body.add_child(crown_col)
		add_child(body)

	_add_multimesh(trunk_mesh, trunk_t, trunk_c)
	_add_multimesh(crown_a, crown_a_t, crown_a_c)
	_add_multimesh(crown_b, crown_b_t, crown_b_c)


# --- восходящие потоки ---------------------------------------------------------------

## Подъём воздуха в точке (м/с^2). Сильнее в центре столба и слабее к его вершине.
func updraft_at(pos: Vector3) -> float:
	var total := 0.0
	for t in thermals:
		var d := Vector2(pos.x - t.x, pos.z - t.y).length() / t.z
		if d < 1.0:
			var edge := 1.0 - d
			total = maxf(total, t.w * edge * edge)
	if total <= 0.0:
		return 0.0
	var ground := height_at(pos.x, pos.z)
	var fade := 1.0 - clampf((pos.y - ground - 80.0) / (THERMAL_TOP - 80.0), 0.0, 1.0)
	return total * fade


func _build_thermals() -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(1.0, 0.95, 0.75, 0.05)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED

	var spots: Array[Vector3] = []   # x, z, радиус
	# три столба вокруг арки: можно кружить и набирать высоту
	for i in 3:
		var angle := TAU / 3.0 * i + 0.6
		spots.append(Vector3(cos(angle) * 58.0, sin(angle) * 58.0, 15.0))
	# несколько столбов на открытой местности
	for i in 5:
		var angle := _rng.randf() * TAU
		var dist := _rng.randf_range(110.0, map_size * 0.36)
		spots.append(Vector3(cos(angle) * dist, sin(angle) * dist, _rng.randf_range(14.0, 22.0)))

	for s in spots:
		thermals.append(Vector4(s.x, s.y, s.z, 6.0))
		var mesh := CylinderMesh.new()
		mesh.top_radius = s.z
		mesh.bottom_radius = s.z
		mesh.height = THERMAL_TOP
		mesh.radial_segments = 12
		mesh.rings = 1
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.material_override = material
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.position = Vector3(s.x, height_at(s.x, s.y) + THERMAL_TOP * 0.5, s.y)
		add_child(instance)


# --- вспомогательное -----------------------------------------------------------------

func _random_ground_position(half: float) -> Vector3:
	for attempt in 20:
		var x := _rng.randf_range(-half, half)
		var z := _rng.randf_range(-half, half)
		var from_center := Vector2(x, z).length()
		if from_center < 32.0 or Vector2(x, z - SPAWN_Z).length() < 12.0:
			continue
		return Vector3(x, height_at(x, z), z)
	return Vector3.INF


func _add_multimesh(mesh: Mesh, transforms: Array[Transform3D], colors: Array[Color]) -> void:
	if transforms.is_empty():
		return
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = mesh
	multimesh.instance_count = transforms.size()
	for i in transforms.size():
		multimesh.set_instance_transform(i, transforms[i])
		multimesh.set_instance_color(i, colors[i])
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	instance.material_override = _prop_material
	add_child(instance)
