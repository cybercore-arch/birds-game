class_name PlayerController
extends BirdController
## Клавиатура и мышь. Работает по физическим клавишам, поэтому
## не зависит от раскладки (русская тоже подходит).

@export var camera_rig: CameraRig
@export var mouse_sensitivity := 0.0025

var _jump_pressed := false


func _input(event: InputEvent) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion:
		if camera_rig:
			camera_rig.look(event.relative * mouse_sensitivity)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_SPACE:
			_jump_pressed = true


func poll(intent: BirdIntent) -> void:
	intent.move = Vector2(
		_axis(KEY_D, KEY_A),
		_axis(KEY_W, KEY_S))
	intent.run = Input.is_physical_key_pressed(KEY_SHIFT)
	intent.jump = _jump_pressed
	intent.jump_held = Input.is_physical_key_pressed(KEY_SPACE)
	_jump_pressed = false

	intent.wings = Input.is_key_pressed(KEY_CTRL)
	intent.wing_left = Input.is_physical_key_pressed(KEY_Q)
	intent.wing_right = Input.is_physical_key_pressed(KEY_E)

	if camera_rig:
		intent.aim_yaw = camera_rig.yaw
		intent.aim_pitch = camera_rig.pitch


func _axis(positive: Key, negative: Key) -> float:
	return float(Input.is_physical_key_pressed(positive)) - float(Input.is_physical_key_pressed(negative))
