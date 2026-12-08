class_name BirdModel
extends Node3D
## Визуальная часть птицы. Собирается в коде из примитивов и плоских многоугольников
## по данным BirdData (потом заменяется настоящей моделью). Нос смотрит в -Z, крылья вдоль X.
## Крыло из двух сегментов (плечо и кисть): раскрытие складывает его назад, взмах качает вверх-вниз.

var _wing_l: Dictionary
var _wing_r: Dictionary
var _legs: Node3D
var _tail: Node3D
var _flap := Vector2.ZERO
var _spread := 0.6
var _ground := 0.0
var _data: BirdData


func build(data: BirdData) -> void:
	_data = data
	for child in get_children():
		remove_child(child)
		child.queue_free()
	scale = Vector3.ONE * data.size

	# Тело
	var body_mesh := SphereMesh.new()
	body_mesh.radius = 0.25
	body_mesh.height = 0.5
	body_mesh.radial_segments = 10
	body_mesh.rings = 5
	var body := _part(body_mesh, data.body_color)
	body.scale = Vector3(1.0, 0.9, 1.75)
	add_child(body)

	# Голова
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.13
	head_mesh.height = 0.26
	head_mesh.radial_segments = 8
	head_mesh.rings = 4
	var head := _part(head_mesh, data.head_color)
	head.position = Vector3(0.0, 0.13, -0.42)
	add_child(head)

	# Клюв (конус, остриё смотрит в -Z)
	var beak_mesh := CylinderMesh.new()
	beak_mesh.top_radius = 0.0
	beak_mesh.bottom_radius = 0.05
	beak_mesh.height = 0.22 * data.beak_length
	beak_mesh.radial_segments = 5
	beak_mesh.rings = 1
	var beak := _part(beak_mesh, data.beak_color)
	beak.rotation.x = -PI * 0.5
	beak.position = Vector3(0.0, 0.11, -0.54 - 0.11 * data.beak_length)
	add_child(beak)

	# Хвост: веер из перьев
	_tail = Node3D.new()
	_tail.position = Vector3(0.0, 0.02, 0.38)
	_tail.add_child(_flat(_tail_points(0.34 * data.tail_length), data.wing_color, false))
	add_child(_tail)

	# Лапы
	_legs = Node3D.new()
	_legs.position = Vector3(0.0, -0.15, 0.05)
	for side in [-1.0, 1.0]:
		var leg_mesh := CylinderMesh.new()
		leg_mesh.top_radius = 0.018
		leg_mesh.bottom_radius = 0.012
		leg_mesh.height = 0.26
		leg_mesh.radial_segments = 4
		var leg := _part(leg_mesh, data.beak_color)
		leg.position = Vector3(0.09 * side, -0.13, 0.0)
		_legs.add_child(leg)
	add_child(_legs)

	# Крылья
	var span := 0.55 * data.wing_span
	_wing_l = _make_wing(data, span, -1.0)
	_wing_r = _make_wing(data, span, 1.0)
	add_child(_wing_l["root"])
	add_child(_wing_r["root"])
	pose(0.0, 0.0, 0.6, false, 1.0)


## Поза крыльев. flap_l/flap_r: -1 крыло вверх ... +1 вниз. spread: 0 сложены ... 1 раскрыты.
func pose(flap_l: float, flap_r: float, spread: float, grounded: bool, delta: float) -> void:
	if _wing_l.is_empty():
		return
	var k := 1.0 - exp(-14.0 * delta)
	_flap = Vector2(lerpf(_flap.x, flap_l, k), lerpf(_flap.y, flap_r, k))
	_spread = lerpf(_spread, spread, 1.0 - exp(-10.0 * delta))
	_ground = lerpf(_ground, 1.0 if grounded else 0.0, 1.0 - exp(-8.0 * delta))
	_apply(_wing_l, _flap.x, -1.0)
	_apply(_wing_r, _flap.y, 1.0)
	_legs.rotation.x = lerpf(1.25, 0.0, _ground)
	_legs.scale = Vector3.ONE * lerpf(0.6, 1.0, _ground)
	_tail.rotation.x = -0.12 * (_spread - 0.5)
	_tail.scale.x = lerpf(0.6, 1.2, _spread)


func _apply(wing: Dictionary, flap: float, side: float) -> void:
	var fold := 1.0 - _spread
	var root: Node3D = wing["root"]
	var hand: Node3D = wing["hand"]
	# взмах: крыло качается вокруг плеча, кисть отстаёт и гнётся сильнее
	var lift := -flap * 0.9 + 0.1 * (1.0 - fold)
	root.rotation = Vector3(0.0, -side * fold * 0.7, side * lift - side * fold * 0.5 * (1.0 - _ground))
	hand.rotation = Vector3(0.0, -side * fold * 2.1, side * (-flap * 0.45 - fold * 0.25))
	# на земле сложенные крылья прижаты к телу
	root.position = Vector3(0.14 * side, 0.1 - 0.05 * _ground, -0.08)


func _make_wing(data: BirdData, span: float, side: float) -> Dictionary:
	var root := Node3D.new()
	var inner_len := span * 0.5
	var outer_len := span * 0.55
	root.add_child(_flat(_wing_points(inner_len, 0.42, 0.34, side, true), data.wing_color, true))
	var hand := Node3D.new()
	hand.position = Vector3(inner_len * side, 0.0, 0.0)
	hand.add_child(_flat(_wing_points(outer_len, 0.34, 0.06, side, false), data.wing_color, true))
	root.add_child(hand)
	return {"root": root, "hand": hand}


## Контур сегмента крыла (в плоскости XZ, передняя кромка у z=-0.12, зубчатая задняя кромка).
func _wing_points(length: float, chord_root: float, chord_tip: float, side: float, inner: bool) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var lead := -0.12
	pts.append(Vector3(0.0, 0.0, lead))
	pts.append(Vector3(length * side, 0.0, lead + (0.0 if inner else 0.02)))
	# задняя кромка: несколько зубцов-перьев от конца к плечу
	var n := 4 if inner else 5
	for i in range(n + 1):
		var t := 1.0 - float(i) / float(n)
		var chord := lerpf(chord_root, chord_tip, t)
		var notch := 0.0 if i % 2 == 0 else 0.07
		pts.append(Vector3(length * t * side, 0.0, lead + chord - notch))
	return pts


func _tail_points(length: float) -> PackedVector3Array:
	var pts := PackedVector3Array()
	pts.append(Vector3(-0.04, 0.0, 0.0))
	pts.append(Vector3(0.04, 0.0, 0.0))
	for i in range(5):
		var t := lerpf(1.0, -1.0, float(i) / 4.0)
		var l := length * (1.0 if i % 2 == 0 else 0.86)
		pts.append(Vector3(0.12 * t, 0.0, l))
	return pts


## Плоский двусторонний многоугольник (веер от первой точки не нужен: контур выпуклый
## достаточно, чтобы строить веером от центра).
func _flat(points: PackedVector3Array, color: Color, wing: bool) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var center := Vector3.ZERO
	for p in points:
		center += p
	center /= float(points.size())
	var edge := color.darkened(0.3)
	# упорядочиваем точки по углу вокруг центра, чтобы контур не пересекал себя
	var order: Array = []
	for i in points.size():
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		var da := points[a] - center
		var db := points[b] - center
		return atan2(da.z, da.x) < atan2(db.z, db.x))
	for i in order.size():
		var a := points[order[i]]
		var b := points[order[(i + 1) % order.size()]]
		for tri in [[center, a, b], [center, b, a]]:
			for j in 3:
				var v: Vector3 = tri[j]
				st.set_color(color if j == 0 else edge)
				st.set_normal(Vector3.UP if tri == [center, a, b] else Vector3.DOWN)
				st.add_vertex(v)
	var instance := MeshInstance3D.new()
	instance.mesh = st.commit()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = 0.9
	instance.material_override = material
	return instance


func _part(mesh: Mesh, color: Color) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.9
	instance.material_override = material
	return instance
