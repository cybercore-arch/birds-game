class_name BirdModel
extends Node3D
## Визуальная часть птицы. Собирается в коде из примитивов по данным BirdData
## (потом заменяется настоящей моделью). Нос смотрит в -Z, крылья вдоль X.

var _wing_l: Node3D
var _wing_r: Node3D


func build(data: BirdData) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	scale = Vector3.ONE * data.size

	# Тело
	var body_mesh := SphereMesh.new()
	body_mesh.radius = 0.25
	body_mesh.height = 0.5
	body_mesh.radial_segments = 8
	body_mesh.rings = 4
	var body := _part(body_mesh, data.body_color)
	body.scale = Vector3(1.0, 0.9, 1.7)
	add_child(body)

	# Голова
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.13
	head_mesh.height = 0.26
	head_mesh.radial_segments = 8
	head_mesh.rings = 4
	var head := _part(head_mesh, data.head_color)
	head.position = Vector3(0.0, 0.12, -0.4)
	add_child(head)

	# Клюв (конус, остриё смотрит в -Z)
	var beak_mesh := CylinderMesh.new()
	beak_mesh.top_radius = 0.0
	beak_mesh.bottom_radius = 0.05
	beak_mesh.height = 0.2 * data.beak_length
	beak_mesh.radial_segments = 5
	beak_mesh.rings = 1
	var beak := _part(beak_mesh, data.beak_color)
	beak.rotation.x = -PI * 0.5
	beak.position = Vector3(0.0, 0.1, -0.52 - 0.1 * data.beak_length)
	add_child(beak)

	# Хвост
	var tail_mesh := BoxMesh.new()
	tail_mesh.size = Vector3(0.22, 0.03, 0.3 * data.tail_length)
	var tail := _part(tail_mesh, data.wing_color)
	tail.position = Vector3(0.0, 0.0, 0.4 + 0.15 * data.tail_length)
	add_child(tail)

	# Крылья: pivot у плеча, сам меш уходит наружу
	var span := 0.55 * data.wing_span
	_wing_l = _make_wing(data, span, -1.0)
	_wing_r = _make_wing(data, span, 1.0)
	add_child(_wing_l)
	add_child(_wing_r)


## Углы крыльев в радианах: положительный = крыло опущено вниз.
func set_wings(left: float, right: float) -> void:
	if _wing_l:
		_wing_l.rotation.z = left
	if _wing_r:
		_wing_r.rotation.z = -right


func _make_wing(data: BirdData, span: float, side: float) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = Vector3(0.18 * side, 0.08, -0.05)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(span, 0.03, 0.4)
	var wing := _part(mesh, data.wing_color)
	wing.position.x = span * 0.5 * side
	pivot.add_child(wing)
	return pivot


func _part(mesh: Mesh, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	instance.material_override = material
	return instance
