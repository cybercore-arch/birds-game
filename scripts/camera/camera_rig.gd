class_name CameraRig
extends Node3D
## Камера от третьего лица на SpringArm3D (не проходит сквозь скалы).
## Свободный взгляд мышью; в режиме крыльев камера сама встаёт за птицу.

## Угол камеры по умолчанию (чуть сверху). Автополёт считает его "ровным" полётом.
const NEUTRAL_PITCH := -0.2

var target: Bird
var yaw := 0.0
var pitch := NEUTRAL_PITCH
var follow_heading := false
var roll_follow := 0.4

var distance := 4.0:
	set(value):
		distance = value
		if _arm:
			_arm.spring_length = value

var look_height := 0.5

var _roll := 0.0
var _fov := 70.0
var _shake_time := 0.0

var _arm: SpringArm3D
var _cam: Camera3D


func _ready() -> void:
	top_level = true
	_arm = SpringArm3D.new()
	_arm.spring_length = distance
	_arm.margin = 0.2
	var shape := SphereShape3D.new()
	shape.radius = 0.25
	_arm.shape = shape
	add_child(_arm)
	_cam = Camera3D.new()
	_cam.far = 2000.0
	_cam.fov = 70.0
	_arm.add_child(_cam)
	_cam.make_current()


func set_target(bird: Bird) -> void:
	target = bird
	if _arm and bird:
		_arm.add_excluded_object(bird.get_rid())
		global_position = bird.global_position
		yaw = bird.yaw


func look(relative: Vector2) -> void:
	yaw -= relative.x
	pitch = clampf(pitch - relative.y, deg_to_rad(-80.0), deg_to_rad(65.0))


func _process(delta: float) -> void:
	if target == null:
		return
	var wanted := target.global_position + Vector3.UP * look_height
	global_position = global_position.lerp(wanted, 1.0 - exp(-25.0 * delta))
	if follow_heading:
		yaw = lerp_angle(yaw, target.yaw, 1.0 - exp(-4.0 * delta))
		pitch = lerpf(pitch, NEUTRAL_PITCH, 1.0 - exp(-2.0 * delta))

	# Ощущение скорости: поле зрения растёт, камера отъезжает и чуть дрожит,
	# горизонт кренится вслед за птицей.
	var airborne: bool = target.mode != Bird.Mode.GROUND and target.data != null
	var vg: float = target.data.cruise_speed if target.data else 15.0
	var s := clampf(target.velocity.length() / vg, 0.0, 2.2) if airborne else 0.0
	var fov_target := 68.0 + 22.0 * clampf(s - 0.5, 0.0, 1.5) / 1.5
	_fov = lerpf(_fov, fov_target, 1.0 - exp(-3.0 * delta))
	_cam.fov = _fov
	_arm.spring_length = distance * (1.0 + 0.12 * s)
	var roll_target: float = target.roll * roll_follow if airborne else 0.0
	_roll = lerpf(_roll, roll_target, 1.0 - exp(-5.0 * delta))
	_shake_time += delta * 40.0
	var shake := clampf(s - 1.25, 0.0, 1.0) * 0.012
	_cam.h_offset = sin(_shake_time) * shake * 10.0
	_cam.v_offset = cos(_shake_time * 1.3) * shake * 10.0
	rotation = Vector3(pitch, yaw, _roll)
