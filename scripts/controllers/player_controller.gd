class_name PlayerController
extends BirdController
## Клавиатура и мышь. Работает по физическим клавишам, поэтому
## не зависит от раскладки (русская тоже подходит).

@export var camera_rig: CameraRig
@export var mouse_sensitivity := 0.0025

var _mouse := Vector2.ZERO
var _jump_pressed := false
var _toggle_pressed := false


func _input(event: InputEvent) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion:
		if Input.is_key_pressed(KEY_CTRL):
			_mouse += event.relative                       # крылья
		elif camera_rig:
			camera_rig.look(event.relative * mouse_sensitivity)  # камера
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_SPACE:
			_jump_pressed = true
		elif event.physical_keycode == KEY_F:
			_toggle_pressed = true


func poll(intent: BirdIntent) -> void:
	intent.move = Vector2(
		_axis(KEY_D, KEY_A),
		_axis(KEY_W, KEY_S))
	intent.run = Input.is_physical_key_pressed(KEY_SHIFT)
	intent.jump = _jump_pressed
	_jump_pressed = false
	intent.toggle_auto_flap = _toggle_pressed
	_toggle_pressed = false

	intent.wings = Input.is_key_pressed(KEY_CTRL)
	intent.wing_left = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_physical_key_pressed(KEY_Q)
	intent.wing_right = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or Input.is_physical_key_pressed(KEY_E)
	intent.mouse_delta = _mouse
	_mouse = Vector2.ZERO

	# полёт: те же клавиши, что на земле, но другой смысл
	intent.nose_up = Input.is_physical_key_pressed(KEY_SPACE)
	intent.nose_down = Input.is_physical_key_pressed(KEY_SHIFT)
	intent.boost = Input.is_physical_key_pressed(KEY_W)
	intent.brake = Input.is_physical_key_pressed(KEY_S)

	if camera_rig:
		intent.aim_yaw = camera_rig.yaw
		intent.aim_pitch = camera_rig.pitch
		camera_rig.follow_heading = intent.wings


func _axis(positive: Key, negative: Key) -> float:
	return float(Input.is_physical_key_pressed(positive)) - float(Input.is_physical_key_pressed(negative))
