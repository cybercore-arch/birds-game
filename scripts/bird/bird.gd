class_name Bird
extends CharacterBody3D
## Птица. Четыре режима:
##   GROUND - ходьба и бег по земле
##   WINGS  - зажат Ctrl: ручное управление крыльями (мышь = взмахи и крен)
##   AUTO   - в воздухе без Ctrl: автополёт, птица летит туда, куда смотрит камера
##   FALL   - в воздухе без скорости: срыв, падение, пока не наберёт скорость

signal mode_changed(new_mode: int)

enum Mode { GROUND, WINGS, AUTO, FALL }

const MODE_NAMES := ["Земля", "Крылья", "Автополёт", "Падение"]

@export var data: BirdData
@export var controller: BirdController

var intent := BirdIntent.new()
var mode: int = Mode.GROUND
var yaw := 0.0
var pitch := 0.0
var roll := 0.0
var roll_target := 0.0
var cruise_target := 0.0
var wing_l := 0.0   ## положение левого крыла: -1 вверх ... +1 вниз
var wing_r := 0.0

var _model: BirdModel
var _shape: CollisionShape3D
var _wing_visual := Vector2.ZERO
var _time := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func _ready() -> void:
	floor_max_angle = deg_to_rad(55.0)
	floor_snap_length = 0.3
	_model = BirdModel.new()
	add_child(_model)
	_shape = CollisionShape3D.new()
	_shape.shape = SphereShape3D.new()
	add_child(_shape)
	if data:
		apply_data(data)


func apply_data(new_data: BirdData) -> void:
	data = new_data
	_model.build(data)
	(_shape.shape as SphereShape3D).radius = 0.3 * data.size
	cruise_target = data.cruise_speed


func teleport(pos: Vector3, new_yaw: float) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	yaw = new_yaw
	pitch = 0.0
	roll = 0.0
	roll_target = 0.0
	_set_mode(Mode.GROUND)


func forward() -> Vector3:
	return -_flight_basis().z


func _physics_process(delta: float) -> void:
	if data == null:
		return
	_time += delta
	if controller:
		controller.poll(intent)
	_update_mode()
	match mode:
		Mode.GROUND:
			_ground(delta)
		Mode.WINGS:
			_wings(delta)
		Mode.AUTO:
			_auto(delta)
		Mode.FALL:
			_fall(delta)
	move_and_slide()
	basis = Basis.from_euler(Vector3(pitch, yaw, roll), EULER_ORDER_YXZ)
	_animate_wings(delta)


# --- режимы -----------------------------------------------------------------

func _update_mode() -> void:
	var forward_speed := velocity.dot(forward())
	var new_mode: int = mode
	if intent.wings:
		new_mode = Mode.WINGS
	elif is_on_floor():
		new_mode = Mode.GROUND
	else:
		# гистерезис, чтобы режим не мигал на границе скорости
		var threshold := data.min_flight_speed * (0.8 if mode == Mode.AUTO else 1.2)
		new_mode = Mode.AUTO if forward_speed >= threshold else Mode.FALL
	_set_mode(new_mode)


func _set_mode(new_mode: int) -> void:
	if new_mode == mode:
		return
	if new_mode == Mode.AUTO:
		cruise_target = clampf(velocity.dot(forward()), data.glide_speed * 0.8, data.max_speed)
	mode = new_mode
	mode_changed.emit(mode)


func _ground(delta: float) -> void:
	var dir := Vector3(intent.move.x, 0.0, -intent.move.y).rotated(Vector3.UP, intent.aim_yaw)
	var moving := dir.length() > 0.01
	var speed := data.run_speed if intent.run else data.walk_speed
	var wanted := dir.normalized() * speed if moving else Vector3.ZERO
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(wanted, data.ground_accel * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if is_on_floor():
		velocity.y = -1.0
		if intent.jump:
			velocity.y = data.jump_velocity
	else:
		velocity.y -= _gravity * delta
	if moving:
		yaw = lerp_angle(yaw, atan2(-dir.x, -dir.z), 1.0 - exp(-12.0 * delta))
	pitch = lerpf(pitch, 0.0, 1.0 - exp(-8.0 * delta))
	roll = lerpf(roll, 0.0, 1.0 - exp(-8.0 * delta))
	roll_target = 0.0


func _wings(delta: float) -> void:
	var pb := _flight_basis()
	var fwd := -pb.z
	var up := pb.y
	var dx := intent.mouse_delta.x
	var dy := intent.mouse_delta.y

	# Какие крылья слушаются мыши: оба, либо только выбранное (ЛКМ/Q, ПКМ/E)
	var use_l := true
	var use_r := true
	if intent.wing_left != intent.wing_right:
		use_l = intent.wing_left
		use_r = intent.wing_right

	# Взмах = движение мыши вниз. Вверх - просто подъём крыла без тяги.
	var stroke := clampf(maxf(dy, 0.0), 0.0, data.max_flap_per_tick)
	var flap_l := stroke if use_l else 0.0
	var flap_r := stroke if use_r else 0.0
	if use_l:
		wing_l = clampf(wing_l + dy * 0.015, -1.0, 1.0)
	if use_r:
		wing_r = clampf(wing_r + dy * 0.015, -1.0, 1.0)
	wing_l = move_toward(wing_l, 0.0, 1.2 * delta)
	wing_r = move_toward(wing_r, 0.0, 1.2 * delta)

	var flap := (flap_l + flap_r) * 0.5
	velocity += (up * data.flap_lift_ratio + fwd * data.flap_thrust_ratio) * flap * data.flap_power

	# Крен: мышь влево/вправо и разница взмахов крыльев
	var max_roll := deg_to_rad(data.max_roll_deg)
	roll_target -= dx * data.roll_mouse_sens + (flap_l - flap_r) * data.roll_flap_gain
	roll_target = move_toward(roll_target, 0.0, data.roll_return * delta)
	roll_target = clampf(roll_target, -max_roll, max_roll)
	roll = lerpf(roll, roll_target, 1.0 - exp(-data.roll_response * delta))

	# W/S - нос вниз/вверх, A/D - подруливание
	pitch = clampf(pitch - intent.move.y * deg_to_rad(data.pitch_rate_deg) * delta, -1.4, 1.4)
	var speed_factor := clampf(velocity.length() / data.glide_speed, 0.0, 1.5)
	yaw += data.bank_turn_rate * sin(roll) * speed_factor * delta
	yaw -= intent.move.x * deg_to_rad(data.key_yaw_rate_deg) * delta

	_aero(delta, false)
	if is_on_floor():
		var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(Vector3.ZERO, data.ground_accel * 0.5 * delta)
		velocity.x = horizontal.x
		velocity.z = horizontal.z


func _auto(delta: float) -> void:
	# Птица сама летит туда, куда смотрит камера
	var yaw_error := wrapf(intent.aim_yaw - yaw, -PI, PI)
	var turn := clampf(yaw_error * 2.5, -1.0, 1.0)
	yaw += turn * deg_to_rad(data.auto_turn_rate_deg) * delta
	roll_target = -turn * deg_to_rad(data.max_roll_deg) * 0.7
	roll = lerpf(roll, roll_target, 1.0 - exp(-5.0 * delta))

	var max_pitch := deg_to_rad(data.auto_max_pitch_deg)
	var pitch_target := clampf(intent.aim_pitch - CameraRig.NEUTRAL_PITCH, -max_pitch, max_pitch)
	pitch = lerpf(pitch, pitch_target, 1.0 - exp(-data.auto_pitch_response * delta))

	# W/S меняют желаемую скорость, тяга её держит
	cruise_target = clampf(
		cruise_target + intent.move.y * data.thrust_accel * 0.6 * delta,
		data.glide_speed * 0.8, data.max_speed)
	var fwd := forward()
	var thrust := clampf((cruise_target - velocity.dot(fwd)) * 3.0, -data.brake_accel, data.thrust_accel)
	velocity += fwd * thrust * delta
	_aero(delta, true)


func _fall(delta: float) -> void:
	pitch = lerpf(pitch, deg_to_rad(-35.0), 1.0 - exp(-1.5 * delta))
	roll_target = 0.0
	roll = lerpf(roll, 0.0, 1.0 - exp(-3.0 * delta))
	_aero(delta, false)


# --- аэродинамика (аркадная) ----------------------------------------------------

## assist = true: автополёт, подъёмная сила всегда равна весу (держит высоту).
## assist = false: подъёмная сила зависит от скорости, ниже min_flight_speed птица падает.
func _aero(delta: float, assist: bool) -> void:
	var pb := _flight_basis()
	var fwd := -pb.z
	var up := pb.y
	var right := pb.x

	velocity.y -= _gravity * delta
	if assist:
		velocity.y += _gravity * delta
	else:
		var forward_speed := maxf(velocity.dot(fwd), 0.0)
		var lift := minf(forward_speed * forward_speed * (_gravity / (data.glide_speed * data.glide_speed)), _gravity * 2.0)
		velocity += up * lift * delta

	# сопротивление воздуха
	var speed_sq := velocity.length_squared()
	if speed_sq > 0.0001:
		velocity -= velocity.normalized() * data.drag * speed_sq * delta

	# скорость выравнивается по носу: боковое скольжение гасится быстро,
	# вертикальное зависит от режима (в ручном - медленно, чтобы взмахи работали)
	var vf := velocity.dot(fwd)
	var vr := velocity.dot(right)
	var vu := velocity.dot(up)
	var up_align := data.align_side if assist else data.align_up
	velocity = fwd * vf + right * vr * exp(-data.align_side * delta) + up * vu * exp(-up_align * delta)

	velocity = velocity.limit_length(data.max_speed * 1.6)


func _flight_basis() -> Basis:
	return Basis.from_euler(Vector3(pitch, yaw, 0.0), EULER_ORDER_YXZ)


# --- визуал -------------------------------------------------------------------

func _animate_wings(delta: float) -> void:
	var target_l := 0.0
	var target_r := 0.0
	match mode:
		Mode.GROUND:
			target_l = 1.35
			target_r = 1.35
		Mode.AUTO:
			target_l = 0.12 + 0.08 * sin(_time * 2.0)
			target_r = target_l
		Mode.FALL:
			target_l = -0.5
			target_r = -0.5
		Mode.WINGS:
			target_l = wing_l * 0.95
			target_r = wing_r * 0.95
	var k := 1.0 - exp(-14.0 * delta)
	_wing_visual = Vector2(
		lerpf(_wing_visual.x, target_l, k),
		lerpf(_wing_visual.y, target_r, k))
	_model.set_wings(_wing_visual.x, _wing_visual.y)
